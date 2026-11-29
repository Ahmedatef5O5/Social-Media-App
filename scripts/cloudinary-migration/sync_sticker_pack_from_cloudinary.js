// sync_sticker_pack_from_cloudinary.js
//
// Reads Cloudinary assets and replaces an official pack by stable key through
// one transactional Supabase RPC. Dry-run never writes to Supabase.
//
// Detects whether each sticker is animated (multi-frame) via Cloudinary's
// `pages` metadata instead of trusting the file extension, since some
// sources (e.g. static PNG exports of Lottie animations) use an animated-
// looking extension but only actually contain a single frame.
//
// IMPORTANT: plain `f_auto` silently serves a single static frame for
// animated assets unless told otherwise — animated stickers must use
// `f_auto:animated` to actually keep playing at delivery time.
//
// Usage:
//   node sync_sticker_pack_from_cloudinary.js --folder "stickers/my-first-pack" --title "My First Pack" --official-key "my-first-pack" --video-mode preserve-audio --dry-run
//
// Setup:
//   npm install cloudinary @supabase/supabase-js dotenv

require('dotenv').config();
const cloudinary = require('cloudinary').v2;
const { createClient } = require('@supabase/supabase-js');

cloudinary.config({
  cloud_name: process.env.CLOUDINARY_CLOUD_NAME,
  api_key: process.env.CLOUDINARY_API_KEY,
  api_secret: process.env.CLOUDINARY_API_SECRET,
});

function parseArgs() {
  const args = process.argv.slice(2);
  const get = (flag) => {
    const i = args.indexOf(flag);
    return i !== -1 ? args[i + 1] : undefined;
  };
  const folder = get('--folder');
  const title = get('--title');
  const officialKey = get('--official-key');
  const legacyPackId = get('--existing-pack-id');
  if (!folder || !title || !officialKey) {
    console.error(
      'Usage: node sync_sticker_pack_from_cloudinary.js --folder "stickers/my-pack" --title "My Pack" --official-key "my-pack" [--existing-pack-id UUID] [--video-mode preserve-audio] [--dry-run]',
    );
    process.exit(1);
  }
  const videoMode = get('--video-mode') || 'legacy';
  if (!['legacy', 'preserve-audio'].includes(videoMode)) {
    throw new Error('--video-mode must be legacy or preserve-audio');
  }
  return { folder, title, officialKey, legacyPackId, videoMode,
    dryRun: args.includes('--dry-run') };
}

// `f_auto` alone will happily serve a static single frame for an animated
// asset — Cloudinary only guarantees the animation survives delivery when
// you explicitly say `f_auto:animated`. Static stickers keep plain `f_auto`
// since there's no animation to protect and it gives Cloudinary more
// freedom to pick the smallest format.
function withAutoDelivery(secureUrl, { isAnimated = false, resourceType = 'image', preserveAudio = false } = {}) {
  if (resourceType === 'video' && preserveAudio) {
    return secureUrl
      .replace('/video/upload/', '/video/upload/c_limit,w_512,h_512,vc_h264:baseline,ac_aac,f_mp4/')
      .replace(/\.[^.\/]+$/i, '.mp4');
  }
  if (!isAnimated) {
    // static asset — let Cloudinary auto-pick the best format/quality
    return secureUrl.replace('/upload/', '/upload/f_auto,q_auto/');
  }

  if (resourceType === 'video') {
    // Video-sourced animated stickers (webm) need explicit awebp + animated
    // flags. f_auto:animated is a no-op on video resources — it only applies
    // to animated *image* fetches (e.g. GIF) — which is why these were
    // silently falling back to a static single frame.
    const url = secureUrl.replace('/upload/', '/upload/fl_awebp,fl_animated,q_auto/');
    return url.replace(/\.webm$/i, '.webp');
  }

  // Animated *image* sources (multi-frame GIF etc.)
  return secureUrl.replace('/upload/', '/upload/f_auto:animated,q_auto/');
}

async function listImagesInFolder(folderPath) {
  async function allPages(fetchPage) {
    const resources = [];
    let cursor;
    do {
      const page = await fetchPage(cursor);
      resources.push(...(page.resources || []));
      cursor = page.next_cursor;
    } while (cursor);
    return resources;
  }
  try {
    const resources = await allPages((cursor) =>
      cloudinary.api.resources_by_asset_folder(folderPath, {
        max_results: 500,
        ...(cursor ? { next_cursor: cursor } : {}),
      }));
    if (resources.length > 0) return resources;
  } catch (_) {
    // Fallback for fixed-folder accounts
  }

  const prefix = folderPath.endsWith('/') ? folderPath : `${folderPath}/`;

  const [images, videos] = await Promise.all(['image', 'video'].map(
    (resourceType) => allPages((cursor) => cloudinary.api.resources({
      type: 'upload', prefix, resource_type: resourceType,
      max_results: 500,
      ...(cursor ? { next_cursor: cursor } : {}),
    })),
  ));
  return [...images, ...videos];
}

// Bulk listing doesn't return frame-count info, so we need one detail
// call per asset to know for sure whether it's actually animated.
// Videos are inherently animated — no need to call the API to confirm.
// Only image resources need the detail call to check `pages` (frame count),
// since a PNG/JPG export of something animated still counts as 1 frame.
async function resolveAnimationInfo(resource, { preserveAudio = false } = {}) {
  if (resource.resource_type === 'video') {
    if (!preserveAudio) return { ...resource, is_animated: true };
    const detail = await cloudinary.api.resource(resource.public_id, {
      resource_type: 'video', type: resource.type || 'upload',
      media_metadata: true,
    });
    if (!Number.isFinite(detail.duration) || detail.duration <= 0 || detail.duration > 45 ||
        !Number.isFinite(detail.width) || detail.width <= 0 ||
        !Number.isFinite(detail.height) || detail.height <= 0) {
      throw new Error(`Invalid or overlong video sticker: ${resource.public_id}`);
    }
    return { ...detail, is_animated: true, duration_ms: Math.round(detail.duration * 1000) };
  }

  try {
    const detail = await cloudinary.api.resource(resource.public_id, {
      resource_type: resource.resource_type || 'image',
      type: resource.type || 'upload',
      pages: true,
    });
    return { ...detail, is_animated: (detail.pages ?? 1) > 1 };
  } catch (err) {
    console.warn(
      `  ⚠ couldn't read frame info for "${resource.public_id}" (${err.message || err}) — treating as static.`,
    );
    return { ...resource, is_animated: false };
  }
}

async function main() {
  const { folder, title, officialKey, legacyPackId, videoMode, dryRun } = parseArgs();

  console.log(`↓ reading images from Cloudinary folder "${folder}"...`);
  const resources = await listImagesInFolder(folder);

  if (resources.length === 0) {
    console.error(
      `❌ no images found in "${folder}". Make sure you uploaded them into that exact folder.`,
    );
    process.exit(1);
  }

  // sort by filename so pack order is predictable
  resources.sort((a, b) => a.public_id.localeCompare(b.public_id));
  console.log(`✓ found ${resources.length} image(s)`);

  console.log('→ checking frame counts (animated vs static)...');
  const detailedResources = [];
  for (const r of resources) {
    const detail = await resolveAnimationInfo(r, {
      preserveAudio: videoMode === 'preserve-audio',
    });

    const looksAnimatedByExtension = ['gif', 'webp'].includes(
      (detail.format || '').toLowerCase(),
    );
    if (looksAnimatedByExtension && !detail.is_animated) {
      console.warn(
        `  ⚠ "${detail.public_id}.${detail.format}" has an animated extension but only 1 frame — it will be stored as static.`,
      );
    }
    detailedResources.push(detail);
  }

  const animatedCount = detailedResources.filter((r) => r.is_animated).length;
  console.log(
    `✓ ${animatedCount} animated / ${detailedResources.length - animatedCount} static`,
  );

  const stickerRows = detailedResources.map((r, index) => {
    if (!Number.isInteger(r.bytes) || r.bytes < 0) {
      throw new Error(`Missing byte size for ${r.public_id}`);
    }
    const isVideo = r.resource_type === 'video' && videoMode === 'preserve-audio';
    const imageUrl = withAutoDelivery(r.secure_url, {
      isAnimated: r.is_animated,
      resourceType: r.resource_type, // 'video' or 'image'
      preserveAudio: isVideo,
    });
    const poster = isVideo
      ? r.secure_url.replace('/video/upload/', '/video/upload/so_0,f_jpg,q_auto/')
        .replace(/\.[^.\/]+$/i, '.jpg')
      : null;
    return {
      image_url: imageUrl,
      sort_order: index,
      is_animated: r.is_animated,
      format: isVideo ? 'mp4' : r.format,
      size_bytes: r.bytes,
      media_type: isVideo ? 'video' : 'image',
      duration_ms: isVideo ? r.duration_ms : null,
      thumbnail_url: poster,
      has_audio: null,
    };
  });
  const coverUrl = stickerRows[0].thumbnail_url || stickerRows[0].image_url;
  const totalSizeBytes = stickerRows.reduce((sum, row) => sum + row.size_bytes, 0);

  if (dryRun) {
    console.log(JSON.stringify({ title, folder, officialKey, legacyPackId,
      videoMode, count: stickerRows.length,
      totalSizeBytes, coverUrl, stickerRows }, null, 2));
    console.log('Dry run: no Supabase writes performed.');
    return;
  }

  const supabase = createClient(
    process.env.SUPABASE_URL,
    process.env.SUPABASE_SERVICE_ROLE_KEY,
  );
  const { data: packId, error: syncError } = await supabase.rpc(
    'sync_official_sticker_pack',
    { p_key: officialKey, p_title: title, p_stickers: stickerRows,
      p_legacy_pack_id: legacyPackId || null },
  );
  if (syncError) throw syncError;

  console.log(
    `✅ done — pack "${title}" (ID: ${packId}) synced successfully with ${stickerRows.length} stickers (${animatedCount} animated).`,
  );
}

module.exports = { parseArgs, withAutoDelivery, listImagesInFolder, resolveAnimationInfo };

if (require.main === module) {
  main().catch((err) => {
    console.error('❌ failed:', err);
    process.exit(1);
  });
}
