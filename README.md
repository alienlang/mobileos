# AlienMobile OS

A capability-secure mobile operating system written in [Alien](https://github.com/alienlang/alien).

**Status: design stage.** Nothing here boots yet. The [architecture](docs/ARCHITECTURE.md) is the current deliverable.

## The idea

One phone userspace, written in pure Alien, on three hosts:

- **Bare metal:** the AlienOS microkernel, with no Linux. First target: QEMU AArch64.
- **Real phones:** a Linux kernel for drivers and process isolation, with no Android userspace.
- **Browser:** the same code compiled to WebAssembly, for development and demos.

Apps start with no ambient authority. Network, contacts, camera and similar access need a grant from the user. Apps
cannot cover the system prompt, and a fake one grants nothing.

## Plan

1. Browser preview: lock screen, launcher, permission prompts and first apps.
2. The same userspace on a Linux kernel in QEMU, then on open phone hardware.
3. The same userspace on the AlienOS microkernel.

See the [architecture](docs/ARCHITECTURE.md) for details, risks and test gates.

## Development

You need an Alien checkout built at the commit in `ALIEN_REV`:

```sh
make check ALIEN_HOME=/path/to/alien
make install-hooks ALIEN_HOME=/path/to/alien
```

`make check` verifies the commits you have not pushed (or the whole history when nothing is ahead of `origin/main`).
`make install-hooks` installs immutable trusted Git `pre-commit` and `pre-push` hooks (with pinned Alien toolchain binaries) outside the working tree under `<git-common-dir>/alien-trusted-hooks.d/v-*`.
Run `make test-gate ALIEN_HOME=/path/to/alien` to run the gate's integration regression suite.

## License

[MIT](LICENSE)
