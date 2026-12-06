// SPDX-License-Identifier: BSD-3-Clause
// Based on MAME cps2crypt.cpp. See LICENSE.txt.

package cps2crypt

type sbox struct {
	table   [64]uint8
	inputs  [6]int8
	outputs [2]uint8
}

// Cipher converts CPS2 opcodes at their CPU byte addresses. Each instance is
// used by a single worker and caches only the address keys it needs.
type Cipher struct {
	master [2]uint32
	upper  int
	first  [4]uint32
	keys   map[uint16][4]uint32
}

// New accepts the 20-byte CPS2 key stored in the ROM set.
func New(key [20]byte) Cipher {
	var decoded [10]uint16
	for i := 0; i < 160; i++ {
		position := (317 - i) % 160
		if key[position/8]>>((position^7)%8)&1 != 0 {
			decoded[i/16] |= 0x8000 >> (i % 16)
		}
	}
	c := Cipher{
		master: [2]uint32{uint32(decoded[0])<<16 | uint32(decoded[1]), uint32(decoded[2])<<16 | uint32(decoded[3])},
		upper:  min(((int(^decoded[9]&0x3ff)<<14)|0x3fff)+1, 0x3ffffe) / 2,
		keys:   make(map[uint16][4]uint32),
	}
	c.first = expand(c.master, expand_key_1[:])
	c.first[0] ^= bit(c.first[0], 1)<<4 ^ bit(c.first[0], 2)<<5 ^ bit(c.first[0], 8)<<11
	c.first[1] ^= bit(c.first[1], 0)<<5 ^ bit(c.first[1], 8)<<11
	c.first[2] ^= bit(c.first[2], 1)<<5 ^ bit(c.first[2], 8)<<11
	return c
}

func (c *Cipher) Encrypt(word uint16, address int) uint16 {
	return c.convert(word, address, true)
}

func (c *Cipher) Decrypt(word uint16, address int) uint16 {
	return c.convert(word, address, false)
}

func (c *Cipher) convert(word uint16, address int, inverse bool) uint16 {
	if address/2 > c.upper {
		return word
	}
	return feistel(word, fn2_group_a, fn2_group_b, &fn2_boxes, c.address_key(uint16(address/2)), inverse)
}

func (c *Cipher) address_key(address uint16) [4]uint32 {
	if key, ok := c.keys[address]; ok {
		return key
	}
	seed := uint32(feistel(address, fn1_group_a, fn1_group_b, &fn1_boxes, c.first, false))
	subkey := c.master
	for i, position := range expand_subkey {
		subkey[i/32] ^= bit(seed, position) << (i % 32)
	}
	key := expand(subkey, expand_key_2[:])
	key[0] ^= bit(key[0], 0)<<5 ^ bit(key[0], 6)<<11
	key[1] ^= bit(key[1], 0)<<5 ^ bit(key[1], 1)<<4
	key[2] ^= bit(key[2], 2)<<5 ^ bit(key[2], 3)<<4 ^ bit(key[2], 7)<<11
	key[3] ^= bit(key[3], 1) << 5
	c.keys[address] = key
	return key
}

func expand(source [2]uint32, positions []uint8) (expanded [4]uint32) {
	for i, pos := range positions {
		expanded[i/24] |= bit(source[pos/32], pos%32) << (i % 24)
	}
	return
}

func bit(word uint32, index uint8) uint32 {
	return word >> index & 1
}

func feistel(word uint16, a, b [8]uint8, boxes *[4][4]sbox, keys [4]uint32, inverse bool) uint16 {
	if inverse {
		left, right := gather(word, a), gather(word, b)
		right ^= round(left, &boxes[3], keys[3])
		left ^= round(right, &boxes[2], keys[2])
		right ^= round(left, &boxes[1], keys[1])
		left ^= round(right, &boxes[0], keys[0])
		return scatter(left, b) | scatter(right, a)
	}
	left, right := gather(word, b), gather(word, a)
	left ^= round(right, &boxes[0], keys[0])
	right ^= round(left, &boxes[1], keys[1])
	left ^= round(right, &boxes[2], keys[2])
	right ^= round(left, &boxes[3], keys[3])
	return scatter(left, a) | scatter(right, b)
}

func gather(word uint16, positions [8]uint8) (result uint8) {
	for i, position := range positions {
		result |= uint8(word>>position&1) << i
	}
	return
}

func scatter(word uint8, positions [8]uint8) (result uint16) {
	for i, position := range positions {
		result |= uint16(word>>i&1) << position
	}
	return
}

func round(data uint8, boxes *[4]sbox, key uint32) (result uint8) {
	for _, box := range boxes {
		lookup := uint8(key & 63)
		for i, position := range box.inputs {
			if position >= 0 {
				lookup ^= (data >> position & 1) << i
			}
		}
		entry := box.table[lookup]
		result |= (entry&1)<<box.outputs[0] | (entry>>1&1)<<box.outputs[1]
		key >>= 6
	}
	return
}
