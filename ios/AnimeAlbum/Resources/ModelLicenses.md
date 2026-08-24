# Model notices

This proof of concept bundles model artifacts from:

- `deepghs/anime_head_detection` `head_detect_v2.0_n_yv11/model.pt` at revision `06604feee81983792a57c21081e539c0ae229833` (repository: MIT; the exported Core ML metadata identifies Ultralytics/AGPL-3.0, so redistribution requires separate review)
- the supplied Phase 2 `rejection-heavy` epoch 3, stage-3 scale 1.0 artifact (source SHA-256 `9f4f4ccd548d579a8f6c119aa11d77f132c5b6796fc2333bfc7becf243036c1d`), derived from `timm/convnext_tiny.dinov3_lvd1689m` at revision `39c7bb32f83c11bbb13cb23058f8852a4dac88ed` (redistribution terms require separate review)
- `deepghs/ccip_onnx` at revision `eb2acdd29af1703388d3d0c04221add322bc9110` for Android (OpenRAIL)

Redistribution outside an internal technical proof must be reviewed against the complete license text in each upstream repository.

# PDQ notice

The duplicate-image detector includes portions of Meta's ThreatExchange PDQ
reference implementation at commit
`baefb4ed67b6cdc1d4c82dbaef858d50866ac424` under the following BSD license:

Copyright (c) Meta Platforms, Inc. and affiliates.

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

- Redistributions of source code must retain the above copyright notice, this
  list of conditions and the following disclaimer.
- Redistributions in binary form must reproduce the above copyright notice,
  this list of conditions and the following disclaimer in the documentation
  and/or other materials provided with the distribution.
- Neither the name Facebook nor the names of its contributors may be used to
  endorse or promote products derived from this software without specific prior
  written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
