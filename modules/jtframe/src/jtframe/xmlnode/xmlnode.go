/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package xmlnode

import (
	"fmt"
	"slices"
	"strconv"
	"strings"
)

type XMLAttr struct {
	Name, Value string
}

type XMLNode struct {
	name, text string
	comment    bool
	attr       []XMLAttr
	children   []*XMLNode
	parent     *XMLNode
	depth      int
	indent_txt bool
}

func MakeNode(name string) (node XMLNode) {
	node.name = name
	return node
}

func (n *XMLNode) Rename(name string) *XMLNode {
	n.name = name
	return n
}

// Child returns the first direct child called name
func (n *XMLNode) Child(name string) *XMLNode {
	for _, c := range n.children {
		if c.name == name {
			return c
		}
	}
	return nil
}

func (n *XMLNode) GetChildren() []*XMLNode {
	return n.children
}

func (n *XMLNode) Clone() *XMLNode {
	return n.clone(nil)
}

func (n *XMLNode) clone(parent *XMLNode) *XMLNode {
	cloned := *n
	cloned.parent = parent
	cloned.attr = slices.Clone(n.attr)
	cloned.children = make([]*XMLNode, len(n.children))
	for i, child := range n.children {
		cloned.children[i] = child.clone(&cloned)
	}
	return &cloned
}

func (n *XMLNode) AddNode(names ...string) *XMLNode {
	var child XMLNode
	child.name = names[0]
	child.parent = n
	n.children = append(n.children, &child)
	child.depth = n.depth + 1
	if len(names) > 1 {
		child.text = names[1]
		for k := 2; k < len(names); k++ {
			child.text = child.text + names[k]
		}
	}
	return &child
}

func (n *XMLNode) RmNode(rm *XMLNode) {
	rest := make([]*XMLNode, 0, len(n.children)-1)
	for _, each := range n.children {
		if each != rm {
			rest = append(rest, each)
		}
	}
	n.children = rest
}

// Inserts a copy of a node
func (n *XMLNode) InsertNode(child XMLNode) *XMLNode {
	child.parent = n
	n.children = append(n.children, &child)
	child.depth = n.depth + 1
	return &child
}

func (n *XMLNode) AddAttr(name, value string) *XMLNode {
	n.attr = append(n.attr, XMLAttr{name, value})
	return n
}

func (n *XMLNode) ChangeAttr(name, value string) *XMLNode {
	for k, _ := range n.attr {
		if n.attr[k].Name == name {
			n.attr[k].Value = value
			return n
		}
	}
	return n.AddAttr(name, value) // Adds it if it doesn't exist
}

func (n *XMLNode) AddIntAttr(name string, value int) *XMLNode {
	n.attr = append(n.attr, XMLAttr{name, strconv.Itoa(value)})
	return n
}

func (n *XMLNode) SetText(value string) *XMLNode {
	n.text = value
	return n
}

func (n *XMLNode) SetIndent() *XMLNode {
	n.indent_txt = true
	return n
}

func (n *XMLNode) AddComment(txt string) *XMLNode {
	child := n.AddNode(txt)
	child.comment = true
	return child
}

func (n *XMLNode) GetAttr(name string) string {
	for _, a := range n.attr {
		if a.Name == name {
			return a.Value
		}
	}
	return ""
}

func (n *XMLNode) IsComment() bool {
	return n.comment
}

func (n *XMLNode) GetName() string {
	return n.name
}

func (n *XMLNode) GetText() string {
	return n.text
}

// FindRecursive returns n or the first node called name below it, depth first
func (n *XMLNode) FindRecursive(name string) (found *XMLNode) {
	if n.name == name {
		return n
	} else {
		for _, each := range n.children {
			found = each.FindRecursive(name)
			if found != nil {
				return found
			}
		}
	}
	found = nil
	return found
}

// MatchChild returns n or the first direct child for which f is true
func (n *XMLNode) MatchChild(f func(n *XMLNode) bool) *XMLNode {
	if f(n) {
		return n
	} else {
		for _, each := range n.children {
			if f(each) {
				return each
			}
		}
	}
	return nil
}

func (n *XMLNode) Dump() string {
	var s, indent string
	for k := 0; k < n.depth; k++ {
		indent += "    "
	}
	if n.comment {
		return indent + "<!-- " + n.name + " -->"
	}
	s = fmt.Sprintf("%s<%s", indent, n.name)
	if len(n.attr) > 0 {
		for _, a := range n.attr {
			s += fmt.Sprintf(" %s=\"%v\"", a.Name, xml_str(a.Value))
		}
	}
	if len(n.text) > 0 {
		// dump text
		s = s + ">"
		if n.indent_txt {
			lines := strings.SplitSeq(xml_str(n.text), "\n")
			for l := range lines {
				s += "\n" + indent
				if len(l) > 0 {
					s += "    " + l
				}
			}
		} else {
			s += xml_str(n.text)
		}
		s = s + fmt.Sprintf("</%s>", n.name)
	} else {
		if len(n.children) > 0 {
			s = s + ">" + n.text
			for _, c := range n.children {
				s = s + "\n" + c.Dump()
			}
			s = s + fmt.Sprintf("\n%s</%s>", indent, n.name)
		} else {
			s = s + "/>"
		}
	}
	return s
}

func (n *XMLNode) CopyChildren(from *XMLNode) {
	for _, child := range from.children {
		n.children = append(n.children, child)
		child.set_depth(n.depth + 1)
	}
}

func (n *XMLNode) set_depth(depth int) {
	n.depth = depth
	child_depth := depth + 1
	for _, child := range n.children {
		child.set_depth(child_depth)
	}
}

func xml_str(in string) string {
	out := strings.ReplaceAll(in, "&", "&amp;")
	out = strings.ReplaceAll(out, "'", "&apos;")
	out = strings.ReplaceAll(out, "<", "&lt;")
	out = strings.ReplaceAll(out, ">", "&gt;")
	out = strings.ReplaceAll(out, `"`, "&quot;")
	return out
}

func (n *XMLNode) FindAll(name string) (all []*XMLNode) {
	all = make([]*XMLNode, 0, 32)
	return n.find_rec(name, all)
}

func (n *XMLNode) find_rec(name string, prev []*XMLNode) (all []*XMLNode) {
	all = prev
	if n.name == name {
		all = append(all, n)
	}
	for _, child := range n.children {
		all = child.find_rec(name, all)
	}
	return all
}

func (n *XMLNode) Parent() *XMLNode {
	return n.parent
}
