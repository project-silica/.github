# Project Silica

![A fused silica prism refracting a narrow beam of light on graphite.](https://raw.githubusercontent.com/project-silica/.github/main/profile/silica-prism.png)

Silica is one operating system for desktops and servers, written in Rust around a small capability microkernel. Drivers and services run isolated in userspace, a program can reach only what it was given a capability for, and every interface is a typed protocol.

What it guarantees and what a stable release holds is in the [specification](https://github.com/project-silica/workshop/blob/main/spec/SPEC.md).

## Repositories

- [workshop](https://github.com/project-silica/workshop) — start here: the specification, the documents, and the pins that make one workspace of the rest
- [devtools](https://github.com/project-silica/devtools) — the tools every repository shares
- [idl](https://github.com/project-silica/idl) — the protocols and their compiler
- [kernel](https://github.com/project-silica/kernel) — the microkernel, its loader and `libsys`
- [system](https://github.com/project-silica/system) — the runtime, services, drivers and desktop
- [os](https://github.com/project-silica/os) — images, and the tests of the whole system
- [toolchain](https://github.com/project-silica/toolchain) — the native compiler and C library, from forks of [rust](https://github.com/project-silica/rust), [cargo](https://github.com/project-silica/cargo), [llvm-project](https://github.com/project-silica/llvm-project) and [mlibc](https://github.com/project-silica/mlibc)
- [gpu](https://github.com/project-silica/gpu), [media](https://github.com/project-silica/media) and [servo](https://github.com/project-silica/servo) — graphics, codecs and the browser
