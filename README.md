# aniu

**A whole bootable game in 7,617 bytes.**

![breakout](game/breakout.gif)

This is a weekend toy. I asked Claude to rewrite my
[Animula VM](https://github.com/hardenedlinux/animula) in pure x86 assembly,
and the result is **aniu**: a tiny Animula that boots straight from BIOS, with
no OS and no libc. Then I wrote Breakout in Scheme, compiled it with my
[laco compiler](https://github.com/hardenedlinux/laco), and appended the
bytecode to the image. Power on and play.

What is Animula? A Scheme VM for microcontrollers. Read all about it at
**[hardenedlinux/animula-docs](https://github.com/hardenedlinux/animula-docs)**.

| What                                        | Bytes     |
|---------------------------------------------|-----------|
| aniu VM, boot sector included               | **5,279** |
| aniu + VGA graphics + keyboard + 60 Hz timer | **5,538** |
| Breakout (laco bytecode)                    | **2,079** |
| **Bootable image, total**                   | **7,617** |

It's a toy, but a real one: closures, tail calls, exceptions, rationals and
floats all work, and it runs every test in laco's test suite (70/70)
byte-for-byte identical to the reference VM.

> [!WARNING]
> **There is no GC.** Nothing is ever freed. Breakout leaks about
> 220 bytes per frame (~13 KB/s at 60 fps). QEMU's default 128 MB lasts
> roughly 2.5 hours, which is plenty for a coffee break. Happy hacking!

## Play

```sh
qemu-system-i386 -drive format=raw,file=game/breakout.img
```

← → move the paddle. Until you touch a key, it plays itself.

Real hardware works too, on legacy BIOS (CSM) machines only:
`dd if=game/breakout.img of=/dev/sdX`. It's untested and it wipes the stick.
Have fun.

## Build it yourself

You need `nasm`, `qemu-system-i386` and Guile 3.0.

```sh
sudo apt install nasm qemu-system-x86 guile-3.0 guile-3.0-dev

# laco
git clone https://github.com/hardenedlinux/laco
cd laco && ./configure && cd ..

# compile the game
laco/pre-inst-env laco/scripts/laco game/breakout.scm -o breakout.lef

# VM + bytecode = bootable image
nasm -f bin -DGFX -o aniu.bin anim.asm
cat aniu.bin breakout.lef > breakout.img
truncate -s 33280 breakout.img

qemu-system-i386 -drive format=raw,file=breakout.img
```

Skip laco entirely by using the prebuilt `game/breakout.lef`.
