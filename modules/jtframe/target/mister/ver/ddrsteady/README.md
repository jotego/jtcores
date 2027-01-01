Two copies of the same requester run against two DDR models with different
random delays. With `steady` set, the game side of `jtframe_mister_ddrsteady`
and the line-frame buffer controller must give the same timing in both. The data
must be right, also when `steady` changes while there are accesses.
