# Golden Axe Enhanced

The Enhanced MRA targets `goldnaxe`, the US set 6 with the
8751 317-123A MCU. It uses the original `goldnaxe.zip` and the existing
`jts16b` core.

- A frog hops from right to left through each bonus camp. Its ground
  position determines its depth among the original sprites throughout
  each hop. It uses sprite frames 588–591 and palette `0x6d`, identified in
  [DeanTheCoder's Golden Axe project](https://github.com/deanthecoder/GoldenAxe).
- Staggered highlights animate the shoreline under Turtle Village and
  the ocean waves later in the stage. The forest sunset adds three blends
  between each pair of original palette keyframes and keeps the original duration.
- A cyan glint follows the neck of a dropped magic potion during its
  first arc and peaks in white. This applies to potions dropped in stages
  and bonus camps. The frog and glints share a sprite-list hook that
  reserves room for the original terminator.
- The vertical camera eases over terrain in stages 3, 5 and 9. The original
  gameplay camera still governs the movement bounds. Foreground, background
  and world sprites follow the filtered camera, and magic keeps its shake.
- An oval, drawn using the System 16B shadow palette, follows each
  player and combat enemy, including potion thieves. Its depth follows
  the ground during jumps.
- In Turtle Village, off-screen waves skip sprite projection and the video
  interrupt scans empty sprite entries in groups. The wave animation and
  the order of visible sprites follow the original game.

Generate the MRA from a configured JTCORES shell.

```sh
jtframe mra s16b --setname goldnaxe --skipPocket
```

Regenerate the manifest with GNU 68000 binutils and the original ROM ZIP.

```sh
jtframe mra s16b --setname goldnaxe --patch --skipPocket --path /path/to/roms
```

The 8751 checks the two byte lanes of the first `0x800` program bytes
at boot and swaps player inputs if either sum differs from stock. Keep
that region intact, including the service checksum words at `0x3f0` and
`0x3f2`.

After changing the assembly or profile, adjust `service_checksum_balance`
at `0x3a3fe` so the patched program's service checksum remains `0x7796`.
Iterate over the 16-bit program words in address order, starting with a
zero accumulator and skipping `0x3f0` through `0x3f7`. XOR each word into
the accumulator, shift right once and XOR `0x8810` if the shifted-out bit
was set. The high bit of the result records the shifted-out bit, so the
step can be reversed. Run forward up to the balancing word and backward
from the target checksum through the tail. Reverse the shift and
conditional XOR once more, then XOR with the forward accumulator to get
the balancing word. Regenerate the manifest and verify the checksum and
character selection from a cold boot.
