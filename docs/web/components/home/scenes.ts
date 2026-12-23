/** Where a device stands: x in vw and y in svh from the stage's middle, its size, turn in degrees and opacity. */
export interface Pose { x: number; y: number; s: number; r: number; o: number }
export type Device = 'tv' | 'browser' | 'ipad' | 'iphone' | 'android';

export const DEVICES: Device[] = ['tv', 'browser', 'ipad', 'iphone', 'android'];
/** The opening, one for each device, and all of them together. */
export const LAST = DEVICES.length + 1;

const pose = (x: number, y: number, s: number, r = 0, o = 1): Pose => ({ x, y, s, r, o });

/** How they stand at the end. */
const TOGETHER: Record<'wide' | 'narrow', Record<Device, Pose>> = {
  wide: { tv: pose(0, 9, 0.74), browser: pose(27, 17, 0.5, -8), ipad: pose(-27, 17, 0.52, 8), iphone: pose(-10, 23, 0.42), android: pose(10, 23, 0.42) },
  narrow: { tv: pose(0, 1, 0.92), browser: pose(23, 20, 0.48), ipad: pose(-23, 20, 0.5), iphone: pose(-9, 26, 0.42), android: pose(9, 26, 0.42) },
};

/** A device waits below, takes its place, leaves upwards, and is back at the end. */
function poseAt(device: Device, scene: number, wide: boolean): Pose {
  const own = DEVICES.indexOf(device) + 1;
  const x = wide ? 17 : 0;
  const y = wide ? -1 : 11;
  if (scene === LAST) return TOGETHER[wide ? 'wide' : 'narrow'][device];
  if (scene === own) return pose(x, y, 1, wide ? -6 : 0);
  if (device === 'tv' && scene === 0) return pose(0, wide ? 35 : 22, 0.95);
  return scene < own ? pose(x + (wide ? 16 : 0), y + 60, 0.8, wide ? -38 : 0, 0) : pose(x - (wide ? 4 : 0), y - 34, 0.6, wide ? 34 : 0, 0);
}

const mix = (a: number, b: number, t: number) => a + (b - a) * t;

/** How long a scene stands still on each side of its own place, out of 1. */
const HOLD = 0.36;

const clamp = (n: number) => Math.min(1, Math.max(0, n));
const smooth = (n: number) => clamp(n) ** 2 * (3 - 2 * clamp(n));

/** Each scene holds for a while before the next one starts. */
const ease = (t: number) => smooth((t - HOLD) / (1 - 2 * HOLD));

export function transformAt(device: Device, progress: number, wide: boolean) {
  const from = Math.min(LAST - 1, Math.floor(progress));
  const t = ease(progress - from);
  const a = poseAt(device, from, wide);
  const b = poseAt(device, from + 1, wide);
  const at = (k: keyof Pose) => Number(mix(a[k], b[k], t).toFixed(3));
  const opacity = at('o');
  return {
    transform: `translate(-50%, -50%) translate3d(${at('x')}vw, ${at('y')}svh, 0) perspective(1400px) rotateY(${at('r')}deg) scale(${at('s')})`,
    opacity: String(opacity),
    visibility: opacity < 0.01 ? ('hidden' as const) : ('visible' as const),
  };
}

/** How far each app scrolls while its device is up, in hundredths of its screen's width. */
const LENGTH: Record<Device, number> = { tv: 66, browser: 35, ipad: 63, iphone: 129, android: 121 };

/** How far through its own scene a device is, from 0 to 1. */
export const within = (device: Device, progress: number) => clamp((progress - DEVICES.indexOf(device) - 1 + HOLD) / (2 * HOLD));

/** How far the app on a device has scrolled, and which of its three points that is about. */
export function appAt(device: Device, progress: number) {
  const q = within(device, progress);
  // One slow glide. It goes back to the top once the device is out of sight; the last one never is, so it goes back on its way.
  const next = DEVICES.indexOf(device) + 2;
  const back = next < LAST ? Number(progress >= next) : smooth((progress - next + 1 - HOLD) / (1 - 2 * HOLD));
  return { y: LENGTH[device] * smooth((q - 0.14) / 0.74) * (1 - back), point: q < 0.36 ? 0 : q < 0.68 ? 1 : 2 };
}

/** How clearly the words of a scene show. */
export const wordsAt = (scene: number, progress: number) => clamp(3.43 - Math.abs(progress - scene) * 7.14);
