import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import '../../../core/themes/app_colors.dart';
import '../../../core/widgets/full_screen_image_viewer.dart';
import '../cubits/create_sticker_pack_cubit/create_sticker_pack_cubit.dart';
import '../cubits/create_sticker_pack_cubit/create_sticker_pack_state.dart';
import 'sticker_grid_item.dart';
import 'package:social_media_app/core/localization/l10n_extension.dart';

class CreateStickerPackStickersSection extends StatelessWidget {
  final ThemeData theme;
  final CreateStickerPackForm state;
  final String sizeMb;
  final CreateStickerPackCubit cubit;

  const CreateStickerPackStickersSection({
    super.key,
    required this.theme,
    required this.state,
    required this.sizeMb,
    required this.cubit,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              context.l10n.stickers,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              context.l10n.t25Mb(
                state.media.length,
                CreateStickerPackForm.maxStickers,
                sizeMb,
              ),
              style: theme.textTheme.labelMedium?.copyWith(
                color: AppColors.grey6,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const Gap(12),
        StickerGridItem(
          media: state.media,
          onAddTap:
              () => showModalBottomSheet<void>(
                context: context,
                builder:
                    (sheetContext) => SafeArea(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ListTile(
                            leading: const Icon(Icons.photo_library_outlined),
                            title: Text(context.l10n.addStickerImages),
                            onTap: () {
                              Navigator.pop(sheetContext);
                              cubit.pickImages();
                            },
                          ),
                          ListTile(
                            leading: const Icon(Icons.video_library_outlined),
                            title: Text(context.l10n.addStickerVideo),
                            onTap: () {
                              Navigator.pop(sheetContext);
                              cubit.pickVideo();
                            },
                          ),
                        ],
                      ),
                    ),
              ),
          onRemove: cubit.removeImage,
          onImageTap: (index, path) {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const FullScreenImageViewer(),
                settings: RouteSettings(
                  arguments: {
                    'url': path,
                    'isLocalFile': true,
                    'tag': 'create_sticker_$index',
                  },
                ),
              ),
            );
          },
        ),
        const Gap(32),
      ],
    );
  }
}
