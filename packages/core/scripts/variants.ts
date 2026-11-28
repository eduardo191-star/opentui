export interface Variant {
  platform: string
  arch: string
  abi?: string
}

export const variants: Variant[] = [
  { platform: "darwin", arch: "x64" },
  { platform: "darwin", arch: "arm64" },
  { platform: "linux", arch: "x64" },
  { platform: "linux", arch: "arm64" },
  { platform: "linux", arch: "x64", abi: "musl" },
  { platform: "linux", arch: "arm64", abi: "musl" },
  { platform: "win32", arch: "x64" },
  { platform: "win32", arch: "arm64" },
  // Android runs on Bionic, not glibc or musl. These variants are built only by
  // the dedicated android workflow: they need the NDK sysroot, so they are kept
  // out of -Dall to keep plain desktop release builds NDK-free.
  { platform: "android", arch: "arm64" },
  { platform: "android", arch: "x64" },
]

/** Variants that require the Android NDK sysroot. */
export const androidVariants: Variant[] = variants.filter((variant) => variant.platform === "android")

/** The variant's suffix in package and symbol directory names, such as linux-x64-musl. */
export function variantName({ platform, arch, abi }: Variant): string {
  return `${platform}-${arch}${abi ? `-${abi}` : ""}`
}

/** The output name of the variant in packages/native/build.zig, its directory under lib/: x86_64-linux-musl. */
export function zigOutputName({ platform, arch, abi }: Variant): string {
  const platformMap: Record<string, string> = { darwin: "macos", win32: "windows", linux: "linux", android: "linux" }
  const archMap: Record<string, string> = { x64: "x86_64", arm64: "aarch64" }
  const base = `${archMap[arch] ?? arch}-${platformMap[platform] ?? platform}`
  // Android is a linux OS target with the android ABI, and build.zig names it
  // aarch64-linux-android. glibc/musl keep their -abi suffix instead.
  if (platform === "android") return `${base}-android`
  return abi ? `${base}-${abi}` : base
}

/** The Zig target triple for a variant, used with `zig build -Dlibrary-target=...`. */
export function zigTargetTriple(variant: Variant): string {
  return zigOutputName(variant)
}
