# jsfxr with Math's own sin, pow and exp, against GMSfxr's (same random numbers)

| case | bytes | samples that differ | largest difference | same length |
|---|---|---|---|---|
| pickupCoin 1 | 9240 | 0 | 0 | yes |
| pickupCoin 7 | 12738 | 0 | 0 | yes |
| pickupCoin 12345 | 10067 | 0 | 0 | yes |
| laserShoot 1 | 7607 | 0 | 0 | yes |
| laserShoot 7 | 16786 | 0 | 0 | yes |
| laserShoot 12345 | 1804 | 0 | 0 | yes |
| explosion 1 | 18785 | 0 | 0 | yes |
| explosion 7 | 4410 | 0 | 0 | yes |
| explosion 12345 | 7937 | 0 | 0 | yes |
| powerUp 1 | 20005 | 0 | 0 | yes |
| powerUp 7 | 3555 | 0 | 0 | yes |
| powerUp 12345 | 14133 | 0 | 0 | yes |
| hitHurt 1 | 3028 | 0 | 0 | yes |
| hitHurt 7 | 7356 | 0 | 0 | yes |
| hitHurt 12345 | 2330 | 0 | 0 | yes |
| jump 1 | 10915 | 0 | 0 | yes |
| jump 7 | 15504 | 0 | 0 | yes |
| jump 12345 | 16391 | 0 | 0 | yes |
| blipSelect 1 | 2918 | 0 | 0 | yes |
| blipSelect 7 | 3724 | 0 | 0 | yes |
| blipSelect 12345 | 5986 | 0 | 0 | yes |
| synth 1 | 68399 | 0 | 0 | yes |
| synth 7 | 161656 | 0 | 0 | yes |
| synth 12345 | 44360 | 0 | 0 | yes |
| tone 1 | 44104 | 0 | 0 | yes |
| tone 7 | 44104 | 0 | 0 | yes |
| tone 12345 | 44104 | 0 | 0 | yes |
| click 1 | 18785 | 0 | 0 | yes |
| click 7 | 597 | 0 | 0 | yes |
| click 12345 | 15881 | 0 | 0 | yes |
| random 1 | 50401 | 0 | 0 | yes |
| random 7 | 162554 | 0 | 0 | yes |
| random 12345 | 98826 | 0 | 0 | yes |
| laserShoot 1, 16-bit | 15214 | 0 | 0 | yes |
| explosion 7, 22050 Hz 16-bit | 4410 | 0 | 0 | yes |
| jump 3, 11025 Hz | 3564 | 0 | 0 | yes |
| powerUp 3, 5512 Hz | 1626 | 0 | 0 | yes |
| pickupCoin 1 mutated with 99 | 10219 | 0 | 0 | yes |
| random 5 mutated with 6 | 119417 | 0 | 0 | yes |
| base58 of laserShoot 2 | 8540 | 0 | 0 | yes |
| base58 of explosion 3 | 23063 | 0 | 0 | yes |
| base58 of synth 4 | 109006 | 0 | 0 | yes |
| base58 of random 8 | 74738 | 0 | 0 | yes |
| everything on, wave 0 | 13252 | 0 | 0 | yes |
| everything on, wave 1 | 13252 | 0 | 0 | yes |
| everything on, wave 2 | 13252 | 0 | 0 | yes |
| everything on, wave 3 | 13252 | 0 | 0 | yes |
| everything on, wave 0, 16-bit | 26504 | 0 | 0 | yes |
| everything on, wave 1, 16-bit | 26504 | 0 | 0 | yes |
| everything on, wave 2, 16-bit | 26504 | 0 | 0 | yes |
| everything on, wave 3, 16-bit | 26504 | 0 | 0 | yes |
| tone, 16-bit | 88208 | 0 | 0 | yes |

32-bit float conversion (base58 text): 0 of 20000 random values decode differently from jsfxr's own.
