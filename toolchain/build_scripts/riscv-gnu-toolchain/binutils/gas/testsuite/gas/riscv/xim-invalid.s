target:
	smopa	4, 0, 0, 0, 0
	smopa	0, 8, 0, 0, 0
	smopa	0, 0, 0, 32, 0
	fdot.2	4, 0, 0, 0
	fmlal.4d	0, 0, 0, 8, 0
	fmlal.4d	0, 0, 0, 0, 8
	mova.tvs16	2, 0, 0, 0, 0, 0
	mova.tvs128	16, 0, 0, 0, 0
	mova.vts128	16, 0, 0, 0, 0
	mova.vtr64	0, 0, 8, 0
	ld1b	32, 0, 0, 0, 0, 0
	ld1d	8, 0, 0, 0, 0, 0, 0
	ld1h	2, 0, 0, 0, 0, 0, 0
	ld1q	16, 0, 0, 0, 0, 0
	ld1w	4, 0, 0, 0, 0, 0, 0
	ldr	0, 32, 0, 0
	ldr	0, 0, 16, 0
	ldr	0, 0, 0, 4
	lim	32, 0, 0
	lim	0, 4096, 0
	lim	0, 0, 2
	zld1b	32, 0, 0, 0
	zld1b	0, 32, 0, 0
	zld1b	0, 0, 32, 0
	zld1b	0, 0, 0, 8
	zldr	0, 512, 0
	zldr	0, 0, 32
	pldr	0, 0, 8
