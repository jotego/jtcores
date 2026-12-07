# The copies to MiSTer need MRHOST (MiSTer host name) and MISTERPASSWD.
# clean restores the original kicker.zip from MAME_ROMS (MAME ROM folder).
MRCOPY = test -n "$$MRHOST" -a -n "$$MISTERPASSWD" || { echo "Define MRHOST and MISTERPASSWD"; exit 1; }; \
	sshpass -p "$$MISTERPASSWD" scp -o "ConnectTimeout 1"

kicker.zip: kicker/477l05.d11
	rm -f kicker.zip
	zip -j kicker.zip kicker/*
	cp kicker/477l05.d11 477l05_x2.d11
	cat kicker/477l05.d11 >> 477l05_x2.d11
	$(MRCOPY) kicker.zip root@$$MRHOST:/media/fat/games/mame

kicker/477l05.d11: kicker.s
	vasm6809 kicker.s -o kicker/477l05.d11 -L kicker.lst -Fbin
	cp kicker/477l05.d11 kicker/477-l05.d11

clean:
	rm -f kicker.zip kicker/477l05.d11 477l05_x2.d11
	test -n "$$MAME_ROMS" || { echo "Define MAME_ROMS"; exit 1; }
	$(MRCOPY) "$$MAME_ROMS/kicker.zip" root@$$MRHOST:/media/fat/games/mame
