set part xc7a100tcsg324-1
if {[version -short] ne "2025.2" || [llength [get_parts -quiet $part]] != 1} {
    puts stderr "Expected Vivado 2025.2 with $part installed"
    exit 1
}
puts "Verified Vivado [version -short] for $part"
exit 0
