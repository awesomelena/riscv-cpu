# geometry/addressing constants - mirror cache.sv and tb_cache_top
CACHEABLE_HI = 0x8000           # addr[31:16] == 0x8000 is cacheable
TOHOST_WORD  = 0x8000_8000 >> 2  # the uncached hole (quasi-MMIO)
LINE_BYTES   = 32
WORDS_PER_LINE = LINE_BYTES // 4


def is_cacheable(addr: int) -> bool:
    """Mirror cache.sv is_cacheable: 0x8000_xxxx minus the tohost hole."""
    return ((addr >> 16) == CACHEABLE_HI) and ((addr >> 2) != TOHOST_WORD)


class PolicyLRU:
    name = "LRU"
    deterministic = True

    def __init__(self, ways):
        self.ways = ways
        self.reset()

    def reset(self):
        self.order = list(range(self.ways))   # front=MRU ... back=LRU

    def touch(self, way):
        self.order.remove(way)
        self.order.insert(0, way)             # move to MRU

    def alloc(self, way):
        self.touch(way)                       # install == promote to MRU

    def victim(self):
        return self.order[-1]                 # LRU end


class PolicyOneBit:
    name = "1b"
    deterministic = True
    needs_shared = True

    def __init__(self, ways, shared=None):
        self.ways = ways
        self.half_n = max(1, ways // 2)
        self.shared = shared if shared is not None else {"cnt": 0}
        self.reset()

    def reset(self):
        self.half = 0

    def touch(self, way):
        self.half = way // self.half_n        # which half was used last

    def alloc(self, way):
        self.touch(way)
        self.shared["cnt"] = (self.shared["cnt"] + 1) % self.half_n

    def victim(self):
        pick = self.shared["cnt"] if self.ways > 2 else 0
        return (1 - self.half) * self.half_n + pick


class PolicyRandom:
    name = "Random"
    deterministic = False    # the harness keys off this

    def __init__(self, ways):
        self.ways = ways
        self._state = 0xACE1   # mirror the RTL seed for a faint resemblance

    def reset(self):
        self._state = 0xACE1

    def touch(self, way):
        pass                   # Random tracks no recency

    def alloc(self, way):
        pass                   # LFSR free-runs; install changes nothing

    def victim(self):
        if self._state & 1:
            self._state = (self._state >> 1) ^ 0xB400
        else:
            self._state = (self._state >> 1)
        return self._state & (self.ways - 1)


class PolicyFIFO:
    name = "FIFO"
    deterministic = True

    def __init__(self, ways):
        self.ways = ways
        self.reset()

    def reset(self):
        self.order = list(range(self.ways))   # front=newest ... back=oldest

    def touch(self, way):
        pass                                  # FIFO ignores hits

    def alloc(self, way):
        # insertion reorders: the filled way becomes newest
        self.order.remove(way)
        self.order.insert(0, way)

    def victim(self):
        return self.order[-1]                 # oldest insertion


class PolicyNRU:
    name = "NRU"
    deterministic = True

    def __init__(self, ways):
        self.ways = ways
        self.reset()

    def reset(self):
        self.ref = [False] * self.ways          # all clear (cold)

    def _set(self, way):
        would_all = all(self.ref[w] or w == way for w in range(self.ways))
        if would_all:
            self.ref = [False] * self.ways
            self.ref[way] = True                 # keep only this way
        else:
            self.ref[way] = True

    def touch(self, way):
        self._set(way)

    def alloc(self, way):
        self._set(way)                           # install also sets the bit

    def victim(self):
        for w in range(self.ways):
            if not self.ref[w]:
                return w
        return 0




class PolicyPLRU:
    name = "PLRU"
    deterministic = True

    def __init__(self, ways):
        self.ways = ways
        self.levels = ways.bit_length() - 1
        assert (ways & (ways - 1)) == 0, "PLRU needs power-of-two ways"
        self.reset()

    def reset(self):
        self.tree = [0] * (self.ways - 1)

    def touch(self, way):
        n = 0
        for d in range(self.levels - 1, -1, -1):
            direction = (way >> d) & 1
            self.tree[n] = 1 - direction      # point away from the touched side
            n = 2 * n + 1 + direction

    def alloc(self, way):
        self.touch(way)                        # a fill is a use

    def victim(self):
        n = 0
        v = 0
        for d in range(self.levels - 1, -1, -1):
            direction = self.tree[n]
            v |= direction << d
            n = 2 * n + 1 + direction
        return v


class PolicySLRU:
    name = "SLRU"
    deterministic = True

    def __init__(self, ways):
        self.ways = ways
        self.prot_cap = max(1, ways // 2)
        self.reset()

    def reset(self):
        self.prob = list(range(self.ways))     # front=MRU ... back=LRU
        self.prot = []

    def touch(self, way):
        if way in self.prot:
            self.prot.remove(way)
        else:
            self.prob.remove(way)
            if len(self.prot) >= self.prot_cap:
                self.prob.insert(0, self.prot.pop())   # demotee -> probation MRU
        self.prot.insert(0, way)

    def alloc(self, way):
        if way in self.prot:
            self.prot.remove(way)
        else:
            self.prob.remove(way)
        self.prob.insert(0, way)

    def victim(self):
        return self.prob[-1] if self.prob else self.prot[-1]


POLICIES = {0: PolicyLRU, 1: PolicyOneBit, 2: PolicyRandom, 3: PolicyFIFO, 4: PolicyNRU,
    5: PolicyPLRU,
    6: PolicySLRU,
}


class CacheModel:

    def __init__(self, sets, ways, policy_code=0, write_back=False):
        self.sets = sets
        self.ways = ways
        self.write_back = write_back
        self.index_bits = sets.bit_length() - 1     # log2(sets)
        self.offset_bits = LINE_BYTES.bit_length() - 1
        PolCls = POLICIES[policy_code]
        # per-set state
        self.tag   = [[None]*ways for _ in range(sets)]   # None = invalid
        self.dirty = [[False]*ways for _ in range(sets)]
        if getattr(PolCls, "needs_shared", False):
            shared = {"cnt": 0}                       # one global state per cache
            self.pol = [PolCls(ways, shared) for _ in range(sets)]
        else:
            self.pol = [PolCls(ways) for _ in range(sets)]

    def _index(self, addr):
        return (addr >> self.offset_bits) & (self.sets - 1)

    def _tag(self, addr):
        return addr >> (self.offset_bits + self.index_bits)

    def access(self, addr, is_write):
        if not is_cacheable(addr):
            return None

        s = self._index(addr)
        t = self._tag(addr)
        tags = self.tag[s]

        # hit?
        if t in tags:
            way = tags.index(t)
            self.pol[s].touch(way)            # hit promotes
            if is_write and self.write_back:
                self.dirty[s][way] = True
            return "hit"

        if is_write and not self.write_back:
            return "miss"

        if None in tags:
            way = tags.index(None)            # lowest invalid
        else:
            way = self.pol[s].victim()        # full set -> policy decides

        self.tag[s][way] = t
        self.dirty[s][way] = (is_write and self.write_back)
        self.pol[s].alloc(way)
        return "miss"

    def invalidate_all(self):
        for s in range(self.sets):
            self.tag[s]   = [None]*self.ways
            self.dirty[s] = [False]*self.ways
