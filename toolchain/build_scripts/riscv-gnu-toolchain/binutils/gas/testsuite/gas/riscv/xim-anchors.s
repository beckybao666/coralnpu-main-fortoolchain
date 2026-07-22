target:
	# Non-zero field-width, ordering, and hardware-word anchors.
	fmopas	0, 1, 2, 3, 4
	smopa	0, 1, 2, 3, 4
	fdot.2	3, 5, 15, 15
	fmlal.4d	3, 2, 0, 0, 4
	mova.tvs16	1, 7, 7, 3, 5, 1
	mova.tvs128	15, 31, 7, 3, 1
	mova.vts128	15, 31, 7, 3, 1
	mova.vtr64	7, 3, 7, 1
	ld1b	31, 30, 15, 7, 3, 1
	ld1d	7, 31, 30, 1, 7, 3, 1
	ld1h	1, 31, 30, 7, 7, 3, 1
	ld1q	15, 31, 30, 7, 3, 1
	ld1w	3, 31, 30, 3, 7, 3, 1
	ldr	1, 2, 3, 1
	st1b	31, 30, 15, 7, 3, 1
	st1d	7, 31, 30, 1, 7, 3, 1
	st1h	1, 31, 30, 7, 7, 3, 1
	st1q	15, 31, 30, 7, 3, 1
	st1w	3, 31, 30, 3, 7, 3, 1
	str	31, 30, 15, 3
	lim	0, 0, 0
	lim	31, 4095, 1
	zero
	zld1b	31, 31, 31, 7
	zld1h	31, 31, 31, 7
	zld1w	31, 31, 31, 7
	zld1d	31, 31, 31, 7
	zldr	31, 511, 31
	pldr	31, 511, 7
	zst1b	31, 31, 31, 7
	zst1h	31, 31, 31, 7
	zst1w	31, 31, 31, 7
	zst1d	31, 31, 31, 7
	zstr	31, 511, 31
	pstr	31, 511, 7
