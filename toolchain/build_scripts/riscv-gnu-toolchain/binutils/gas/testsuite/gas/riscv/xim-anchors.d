#as: -march=rv32i_xim
#objdump: -dr

.*:[ \t]+file format .*

Disassembly of section .text:

0+000 <target>:
[ \t]+[0-9a-f]+:[ \t]+0834482b[ \t]+fmopas[ \t]+0,1,2,3,4
[ \t]+[0-9a-f]+:[ \t]+1634482b[ \t]+smopa[ \t]+0,1,2,3,4
[ \t]+[0-9a-f]+:[ \t]+3be7ea2b[ \t]+fdot\.2[ \t]+3,5,15,15
[ \t]+[0-9a-f]+:[ \t]+4880642b[ \t]+fmlal\.4d[ \t]+3,2,0,0,4
[ \t]+[0-9a-f]+:[ \t]+287beaab[ \t]+mova\.tvs16[ \t]+1,7,7,3,5,1
[ \t]+[0-9a-f]+:[ \t]+2ffbe7ab[ \t]+mova\.tvs128[ \t]+15,31,7,3,1
[ \t]+[0-9a-f]+:[ \t]+39fbe7ab[ \t]+mova\.vts128[ \t]+15,31,7,3,1
[ \t]+[0-9a-f]+:[ \t]+700be3ab[ \t]+mova\.vtr64[ \t]+7,3,7,1
[ \t]+[0-9a-f]+:[ \t]+0fbfffdb[ \t]+ld1b[ \t]+31,30,15,7,3,1
[ \t]+[0-9a-f]+:[ \t]+17bfffdb[ \t]+ld1d[ \t]+7,31,30,1,7,3,1
[ \t]+[0-9a-f]+:[ \t]+1fbfffdb[ \t]+ld1h[ \t]+1,31,30,7,7,3,1
[ \t]+[0-9a-f]+:[ \t]+27bfffdb[ \t]+ld1q[ \t]+15,31,30,7,3,1
[ \t]+[0-9a-f]+:[ \t]+2fbfffdb[ \t]+ld1w[ \t]+3,31,30,3,7,3,1
[ \t]+[0-9a-f]+:[ \t]+308c20db[ \t]+ldr[ \t]+1,2,3,1
[ \t]+[0-9a-f]+:[ \t]+3fbfffdb[ \t]+st1b[ \t]+31,30,15,7,3,1
[ \t]+[0-9a-f]+:[ \t]+47bfffdb[ \t]+st1d[ \t]+7,31,30,1,7,3,1
[ \t]+[0-9a-f]+:[ \t]+4fbfffdb[ \t]+st1h[ \t]+1,31,30,7,7,3,1
[ \t]+[0-9a-f]+:[ \t]+57bfffdb[ \t]+st1q[ \t]+15,31,30,7,3,1
[ \t]+[0-9a-f]+:[ \t]+5fbfffdb[ \t]+st1w[ \t]+3,31,30,3,7,3,1
[ \t]+[0-9a-f]+:[ \t]+67bc6fdb[ \t]+str[ \t]+31,30,15,3
[ \t]+[0-9a-f]+:[ \t]+7800002b[ \t]+lim[ \t]+0,0,0
[ \t]+[0-9a-f]+:[ \t]+79ffffab[ \t]+lim[ \t]+31,4095,1
[ \t]+[0-9a-f]+:[ \t]+7600002b[ \t]+zero
[ \t]+[0-9a-f]+:[ \t]+6ffe7fdb[ \t]+zld1b[ \t]+31,31,31,7
[ \t]+[0-9a-f]+:[ \t]+77fe7fdb[ \t]+zld1h[ \t]+31,31,31,7
[ \t]+[0-9a-f]+:[ \t]+7ffe7fdb[ \t]+zld1w[ \t]+31,31,31,7
[ \t]+[0-9a-f]+:[ \t]+87fe7fdb[ \t]+zld1d[ \t]+31,31,31,7
[ \t]+[0-9a-f]+:[ \t]+8ffdffdb[ \t]+zldr[ \t]+31,511,31
[ \t]+[0-9a-f]+:[ \t]+97fc7fdb[ \t]+pldr[ \t]+31,511,7
[ \t]+[0-9a-f]+:[ \t]+9ffe7fdb[ \t]+zst1b[ \t]+31,31,31,7
[ \t]+[0-9a-f]+:[ \t]+a7fe7fdb[ \t]+zst1h[ \t]+31,31,31,7
[ \t]+[0-9a-f]+:[ \t]+affe7fdb[ \t]+zst1w[ \t]+31,31,31,7
[ \t]+[0-9a-f]+:[ \t]+b7fe7fdb[ \t]+zst1d[ \t]+31,31,31,7
[ \t]+[0-9a-f]+:[ \t]+bffdffdb[ \t]+zstr[ \t]+31,511,31
[ \t]+[0-9a-f]+:[ \t]+c7fc7fdb[ \t]+pstr[ \t]+31,511,7
