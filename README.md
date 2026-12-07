# Randomness in Delphi
Presentation by Jim McKeeth from CodeRage 2026.

## The math and science of Random Numbers in Delphi and C++Builder.

“Computers can’t make real random numbers,” is a myth. What are “real random numbers” anyway? I’ve always found random numbers fascinating, but have been especially obsessed lately. I've found they are way more interesting than I realized.

Humans are terrible at probability and statistics. In GenAI we call randomness *temperature*, and use it as a proxy for creativity. This makes it even more important to understand random numbers and their role in our world.

You know Cloudflare’s lava lamp powered “Wall of Entropy,” well it turns out the original creator of LavaRand came up with an even better and easier solution, but it doesn’t look as cool. If you want a little more entropy in your life Cloudflare is part of the League of Entropy, which offers a free distributed randomness beacon similar to the one offered by the NIST. 

Speaking of the National Institute of Standards (NIST), they maintain guides on generating and validating random numbers. These are mostly focused around random numbers and cryptography. So naturally we will take a look at those as well. 

I collect random number generators, and recently I’ve built a few new hardware random number devices, including a quantum random number generator using fiber optics. Why do I need a QRNG? I’m glad you asked…

If you call it uncertainty, chaos, unpredictable, randomness, or fate, there are some things just beyond our understanding. This is more than just math and physics, there is also a psychological and philosophical element to it. Don’t worry, I’ll keep things mostly focused on math, algorithms, hardware, and code. Getting really random is easier than you might expect, but there are still advantages for less random sources. The key is knowing the difference. 

## Links for demonstrations and more information

Some of these are works in progress. If you encounter a broken link let me know.

* [**pcg-pascal**](https://github.com/jimmckeeth/pcg-pascal) - Implementation of [PCG family Random Number Generators](https://pcg-random.org/) for Delphi and Free Pascal.
* [**tlock-Delphi**](https://github.com/jimmckeeth/tlock-Delphi) - Delphi implementation of the [Drand Timelock](https://docs.drand.love/docs/timelock-encryption/) encryption library and cli. 
* [**DelphiCSPRNG**](https://github.com/jimmckeeth/DelphiCSPRNG) - A cross-platform Cryptographically-Secure Random Number Generator (CSPRNG) for Delphi relying on native operating systems providers.
* [**prng-pascal**](https://github.com/jimmckeeth/prng-pascal) - A collection of Random Number Generators in Object Pascal for Delphi and Free Pascal.
* [**HashLib4Pascal**](https://github.com/jimmckeeth/HashLib4Pascal) - Hashing for Modern Object Pascal Delphi (forked from [Xor-el/HashLib4Pascal](https://github.com/Xor-el/HashLib4Pascal))
* [**ChaChaPascal**](https://github.com/jimmckeeth/ChaChaPascal) - [ChaCha/Salsa20 (CSPRNG, Hash, cipher)](https://cr.yp.to/chacha.html) implementation in Object Pascal, FPC, and Delphi. Optimized for performance and accuracy across multiple platforms. ChaCha is designed by Daniel J. Bernstein.
* [**John von Neumann's Extraction**](https://gist.github.com/jimmckeeth/46668c453811dcd18d598f379bd5030c) - Delphi (Object Pascal) example of extracting unbiased bits from a TBits instance using John von Neumann's randomness extractor. This is for historical reference and is inefficient by modern standards.
* [**PractRand**](https://github.com/jimmckeeth/PractRand) - [Practically Random](https://pracrand.sourceforge.net/) statistical test suite - a fork with slight updates. (forked from [sf.net/projects/pracrand/](https://sourceforge.net/projects/pracrand/))
* [**EntropyLoop**](https://github.com/jimmckeeth/EntropyLoop) - A Fully Open Source, Low Cost Phase-Diffusion Quantum Random Number Generator Using Off the Shelf Parts. (forked from [QuantumVillage/EntropyLoop](https://github.com/QuantumVillage/EntropyLoop))
* [**rp2040-trustm-bridge**](https://github.com/jimmckeeth/rp2040-trustm-bridge) - A simple bridge over RP2040 to the [OPTIGA Trust M](https://www.adafruit.com/product/4351) cryptographic module.
* [**lavalamp**](https://jimmckeeth.github.io/lavalamp/) - Lava lamp simulator with WebGL (forked from [lucia-gomez/lava-lamp](https://github.com/lucia-gomez/lava-lamp)) updated to use cryptographically secure random numbers. 
* [**trustm-matrix**](https://github.com/jimmckeeth/trustm-matrix) - RGB Matrix displaying TRUE random numbers from the OPTIGA Trust M.
* [**Rad-QRNG-CAJOE-Arduino**](https://github.com/jimmckeeth/Rad-QRNG-CAJOE-Arduino) - Radiation based quantum entropy capture via CAJOE Geiger Counter and Arduino at home.
* [**modular-entropy-blender**](https://github.com/jimmckeeth/modular-entropy-blender) - Experiment in collecting and blending entropy from different sources to explore the NIST guidelines on entropy.
* [**entropy-beacon-explorer**](https://jimmckeeth.github.io/entropy-beacon-explorer/) - A real-time explorer of public randomness beacons — [drand](https://drand.love/) (League of Entropy), the [NIST Beacon](https://csrc.nist.gov/projects/interoperable-randomness-beacons/beacon-20) and Brazil's [INMETRO Beacon](https://beacon.inmetro.gov.br/) — built as a static web app for [GitHub Pages](https://jimmckeeth.github.io/entropy-beacon-explorer/).

----

[License](LICENSE.md): Creative Commons Attribution-ShareAlike 4.0 International
