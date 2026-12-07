/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package xmlnode

import (
	"encoding/xml"
	"errors"
	"fmt"
	"io"
	"os"
	"strings"
)

func ReadFile(filename string) (*XMLNode, error) {
	f, e := os.Open(filename)
	if e != nil {
		return nil, e
	}
	defer f.Close()
	return read_stream(f)
}

func read_stream(f io.Reader) (*XMLNode, error) {
	dec := xml.NewDecoder(f)
	var root, cur *XMLNode
	for {
		token, e := dec.Token()
		if errors.Is(e, io.EOF) {
			if root == nil {
				return nil, fmt.Errorf("The file was empty")
			}
			return root, nil
		}
		if e != nil {
			return nil, e
		}
		switch t := token.(type) {
		case xml.StartElement:
			name := t.Name.Local
			if root == nil {
				n := MakeNode(name)
				root = &n
				cur = root
			} else {
				cur = cur.AddNode(name)
			}
			for _, attr := range t.Attr {
				cur.AddAttr(attr.Name.Local, attr.Value)
			}
		case xml.EndElement:
			cur.drop_layout_text()
			cur = cur.Parent()
		case xml.CharData:
			if cur != nil {
				cur.text += string(t)
			}
		}
	}
}

// drop_layout_text removes the white space that indents the children
// of a node, as Dump ignores the children of a node with text
func (n *XMLNode) drop_layout_text() {
	if len(n.children) > 0 && strings.TrimSpace(n.text) == "" {
		n.text = ""
	}
}
