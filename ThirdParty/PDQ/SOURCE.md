# Meta PDQ reference implementation

- Repository: https://github.com/facebook/ThreatExchange
- Commit: `baefb4ed67b6cdc1d4c82dbaef858d50866ac424`
- Imported paths: `pdq/cpp/common`, `pdq/cpp/downscaling`, and `pdq/cpp/hashing`
- License: BSD License in `pdq/cpp/LICENSE`

Only the files required by the image hasher are included. Image decoding is
provided by the app through Apple Core Graphics; Meta's optional CImg adapter
is not included.

The Core Graphics RGBA8 conversion was checked with Meta's
`bridge-1-original.jpg` regression image: quality was 100 and the hash was at
Hamming distance 6 from the C++ reference output, within Meta's recommended
cross-platform implementation tolerance of 10 for quality scores of at least
80.
