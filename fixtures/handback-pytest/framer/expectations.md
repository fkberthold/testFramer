# Expectations

### doc-1 (rank 2) [claude]
Claim: the README names the volume among the sizes the package gives.
Source: sut/README.md:3
Layer: unit
Area: sut/src/boxes/__init__.py
Confidence: high, the README says it

### doc-1001 (rank 2) [claude]
Claim: the surface of a box is twice the sum of its three faces.
Source: https://github.com/example/boxes/issues/7 (read 2026-12-10)
Layer: unit
Area: sut/src/boxes/__init__.py
Confidence: high, the issue states it and the docstring says six faces
Known-bug: open since 2026-11-30, "surface is half what it should be"
