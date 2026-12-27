/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"archive/zip"
	"fmt"
	"io"
	"io/fs"
	"path/filepath"
	"strings"
)

func (bld *rom_builder) get_zipfile(name string) (zipfile *zip.ReadCloser, e error) {
	zf, ok := bld.zips[name]
	if ok {
		return zf, nil
	}
	// Try to open the zipfile
	path := filepath.Join(bld.zippath, name)
	zf, e = zip.OpenReader(path)
	if e != nil {
		// As both merged and unmerged sets may be specified, it is
		// normal to fail to open files
		// fmt.Printf("Error while parsing zip file %s ",path)
		// fmt.Println(e)
		return nil, e
	}
	bld.zips[name] = zf
	return zf, nil
}

func (bld *rom_builder) close() {
	for _, each := range bld.zips {
		each.Close()
	}
	clear(bld.zips)
}

// ReadZipEntry returns the file name from the first zip that holds it.
// Each zip in zips is looked for in every folder of folders
func ReadZipEntry(folders, zips []string, name string) ([]byte, error) {
	for _, dir := range folders {
		for _, each := range zips {
			data, e := read_zip_entry(filepath.Join(dir, each), name)
			if e != nil || data != nil {
				return data, e
			}
		}
	}
	return nil, fmt.Errorf("%s not found in %s: %w", name, strings.Join(zips, ", "), fs.ErrNotExist)
}

// read_zip_entry returns nil without error when the zip or the file is missing
func read_zip_entry(path, name string) ([]byte, error) {
	zr, e := zip.OpenReader(path)
	if e != nil {
		return nil, nil
	}
	defer zr.Close()
	for _, f := range zr.File {
		if f.Name != name {
			continue
		}
		r, e := f.Open()
		if e != nil {
			return nil, e
		}
		defer r.Close()
		return io.ReadAll(r)
	}
	return nil, nil
}
