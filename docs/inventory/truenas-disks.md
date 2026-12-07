# TrueNAS disks

_Generated 2026-12-07 16:49 EST on `freenas.lan.qidux.com` by [`scripts/truenas-disk-snapshot.sh`](../../scripts/truenas-disk-snapshot.sh)._
_Don't edit by hand. Run `just nas-snapshot` and commit with the reason for the change._

Pool `Primary`: **DEGRADED**. Last scan: resilver in progress since Mon Dec  7 15:51:51 2026

"HBA target" is the target from `camcontrol devlist`. It has matched the HBA slot in kernel logs so far.

| Serial | Model | Capacity | Firmware | Device | HBA target | Pool state | Errors R/W/C | SMART | Power-on h | Power cycles | Realloc (5) | Uncorr (187) | Timeouts (188) | Power-loss retracts (192) | Pending (197) | Offline unc (198) | CRC (199) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| ZRT1TP30 | ST12000NM002J-2TY133 | 12.0 TB | PAL9 | da0 | 0 | ONLINE | 0/0/0 | PASSED | 2319 | 5 | 0 | 0 | 0 | 4 | 0 | 0 | 0 |
| ZA211E3R | ST10000NM0016-1TT101 | 10.0 TB | SND0 | da1 | 1 | ONLINE | 0/0/0 | PASSED | 19426 | 23 | 8 | 0 | 0 | 174 | 0 | 0 | 0 |
| ZRT1TP3S | ST12000NM002J-2TY133 | 12.0 TB | PAL9 | da2 | 2 | ONLINE | 0/0/0 | PASSED | 2310 | 4 | 0 | 0 | 0 | 4 | 0 | 0 | 0 |
| ZA25YR0G | ST10000NM0016-1TT101 | 10.0 TB | SND0 | da3 | 3 | ONLINE | 0/0/0 | PASSED | 17468 | 14 | 24 | 0 | 0 | 229 | 0 | 0 | 0 |
| JEJUBZHZ | WDC WD100EMAZ-00WJTA0 | 10.0 TB | 83.H0A83 | da4 | 9 | FAULTED | 6/0/0 | PASSED | 53631 | 68 | 0 | - | - | 2275 | 0 | 0 | 0 |
| ZA20T1JR | ST10000NM0016-1TT101 | 10.0 TB | SNB0 | da5 | 10 | ONLINE | 0/0/0 | PASSED | 15698 | 15 | 0 | 0 | 0 | 16 | 0 | 0 | 0 |
| 29J0A1XXFKQE | TOSHIBA MG06ACA10TE | 10.0 TB | 0107 | da6 | 8 | ONLINE | 0/0/0 | PASSED | 62615 | 63 | 0 | - | - | 57 | 0 | 0 | 0 |
| S5H7NS0N407270Z | Samsung SSD 970 EVO 500GB | 500 GB | 2B2QEXE7 | nvd0 |  | not in Primary | - | PASSED | - | - | - | - | - | - | - | - | - |
