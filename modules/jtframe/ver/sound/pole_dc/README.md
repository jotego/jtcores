# DC level of the audio filters

Run `simunit.sh` here after sourcing `setprj.sh`. The low-pass filters must
settle at the exact input level and the high-pass filters at zero, from above
and below and at both ends of the range. A square wave without DC must keep a
mean output of zero.
