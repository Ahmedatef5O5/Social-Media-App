const assert = require('node:assert/strict');
const test = require('node:test');
const { withAutoDelivery, parseArgs } = require('./sync_sticker_pack_from_cloudinary');

test('explicit preserve-audio mode delivers MP4 without a mute transformation', () => {
  const url = withAutoDelivery(
    'https://res.cloudinary.com/demo/video/upload/v1/clip.webm',
    { resourceType: 'video', isAnimated: true, preserveAudio: true },
  );
  assert.match(url, /vc_h264:baseline,ac_aac,f_mp4/);
  assert.match(url, /\/clip\.mp4$/);
  assert.doesNotMatch(url, /e_mute/);
});

test('legacy video source remains animated WebP unless opted in', () => {
  const url = withAutoDelivery(
    'https://res.cloudinary.com/demo/video/upload/v1/old.webm',
    { resourceType: 'video', isAnimated: true },
  );
  assert.match(url, /fl_awebp,fl_animated/);
  assert.match(url, /\/old\.webp$/);
});

test('official key is required and dry-run option is explicit', () => {
  const previous = process.argv;
  try {
    process.argv = ['node', 'sync', '--folder', 'stickers/demo', '--title',
      'Demo', '--official-key', 'demo', '--dry-run'];
    const args = parseArgs();
    assert.equal(args.officialKey, 'demo');
    assert.equal(args.dryRun, true);
    assert.equal(args.videoMode, 'legacy');
  } finally {
    process.argv = previous;
  }
});
