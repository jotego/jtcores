/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 6-12-2026 */

package common

import (
	"reflect"

	"gopkg.in/yaml.v2"
)

// UnmarshalYAML decodes a configuration file into out, which may hold values
// from a previous file. Keys that match no field, and repeated keys, are
// errors that give the key and its line. The check decodes into a new value of
// the same type, as the yaml package reports a key already in a map of out as
// repeated. It covers every type, including the values that UnmarshalYAML
// methods pass to unmarshal
//
// Do not upgrade to yaml.v3: it skips blank entries in a sequence, which
// breaks the idle cycles of the ucode YAML files (jtcores issue 904)
func UnmarshalYAML(buf []byte, out any) error {
	fresh := reflect.New(reflect.TypeOf(out).Elem()).Interface()
	if e := yaml.UnmarshalStrict(buf, fresh); e != nil {
		return e
	}
	return yaml.Unmarshal(buf, out)
}
