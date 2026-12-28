import 'package:flutter/material.dart';
import '../../constants/theme.dart';
import '../../models/media_item.dart';
import '../../models/settings_model.dart';
import '../components/app_skeleton.dart';
import '../components/liquid_glass.dart';

class EpisodesDrawer extends StatefulWidget {
  final List<Episode> episodes;
  final String? currentEpisodeId;
  final int selectedSeason;
  final List<int> availableSeasons;
  final ValueChanged<int> onSelectSeason;
  final ValueChanged<Episode> onSelectEpisode;
  final VoidCallback onClose;
  final bool isLoading;

  const EpisodesDrawer({
    super.key,
    required this.episodes,
    this.currentEpisodeId,
    required this.selectedSeason,
    required this.availableSeasons,
    required this.onSelectSeason,
    required this.onSelectEpisode,
    required this.onClose,
    this.isLoading = false,
  });

  @override
  State<EpisodesDrawer> createState() => _EpisodesDrawerState();
}

class _EpisodesDrawerState extends State<EpisodesDrawer> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final useLiquidGlass =
        resolveAppSurfaceStyle(context) == UiSurfaceStyle.liquidGlass;
    final qRaw = _query.trim().toLowerCase();
    final qNum = qRaw.replaceAll(RegExp(r'[^0-9]'), '');
    final visibleEpisodes = qRaw.isEmpty
        ? widget.episodes
        : widget.episodes.where((ep) {
            final numStr = ep.number.toString();
            if (qNum.isNotEmpty && numStr == qNum) return true;
            if (qNum.isNotEmpty &&
                numStr.contains(qNum) &&
                (qRaw == numStr ||
                    qRaw.startsWith('ep') ||
                    qRaw.startsWith('e$qNum'))) {
              return true;
            }
            return ep.title.toLowerCase().contains(qRaw) ||
                'ep $numStr'.contains(qRaw);
          }).toList();

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: useLiquidGlass
                ? Colors.transparent
                : AppColors.surfaceElevated,
            border: const Border(
              bottom: BorderSide(color: AppColors.surfaceBorder),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.video_library_rounded,
                color: AppColors.accent,
                size: 20,
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Episodes',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              // Season Selector Dropdown
              if (widget.availableSeasons.length > 1)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.surfaceBorder),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value: widget.selectedSeason,
                      dropdownColor: AppColors.surfaceElevated,
                      isDense: true,
                      icon: const Icon(
                        Icons.arrow_drop_down,
                        color: Colors.white70,
                        size: 20,
                      ),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                      items: widget.availableSeasons.map((s) {
                        return DropdownMenuItem<int>(
                          value: s,
                          child: Text('Season $s'),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) widget.onSelectSeason(val);
                      },
                    ),
                  ),
                ),
              IconButton(
                icon: const Icon(
                  Icons.close_rounded,
                  color: Colors.white54,
                  size: 20,
                ),
                onPressed: widget.onClose,
                tooltip: 'Close',
              ),
            ],
          ),
        ),

        if (widget.episodes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _query = v),
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Search episode...',
                hintStyle: const TextStyle(
                  color: Colors.white38,
                  fontSize: 12.5,
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: Colors.white54,
                  size: 17,
                ),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white54,
                          size: 16,
                        ),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
                isDense: true,
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.06),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: AppColors.surfaceBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: AppColors.surfaceBorder),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: AppColors.accentBright),
                ),
              ),
            ),
          ),

        // Episodes List
        Expanded(
          child: widget.isLoading
              ? const SingleChildScrollView(
                  padding: EdgeInsets.all(12),
                  child: EpisodeListSkeleton(count: 6, forceDark: true),
                )
              : widget.episodes.isEmpty
              ? Center(
                  child: Text(
                    'No episodes available',
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.5),
                      fontSize: 13,
                    ),
                  ),
                )
              : visibleEpisodes.isEmpty
              ? Center(
                  child: Text(
                    'No episodes match "$_query"',
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.55),
                      fontSize: 13,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: visibleEpisodes.length,
                  separatorBuilder: (_, __) =>
                      const Divider(color: AppColors.surfaceBorder, height: 1),
                  itemBuilder: (context, index) {
                    final ep = visibleEpisodes[index];
                    final isPlaying =
                        ep.id == widget.currentEpisodeId ||
                        (widget.currentEpisodeId == null &&
                            index == 0 &&
                            qRaw.isEmpty);

                    return InkWell(
                      onTap: () => widget.onSelectEpisode(ep),
                      child: Container(
                        color: isPlaying
                            ? AppColors.accent.withOpacity(0.12)
                            : Colors.transparent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Number / Icon Box
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: isPlaying
                                    ? AppColors.accent
                                    : AppColors.surfaceElevated,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Center(
                                child: isPlaying
                                    ? const Icon(
                                        Icons.play_arrow_rounded,
                                        color: Colors.white,
                                        size: 20,
                                      )
                                    : Text(
                                        '${ep.number}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            // Title & Overview
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          ep.title.isNotEmpty
                                              ? ep.title
                                              : 'Episode ${ep.number}',
                                          style: TextStyle(
                                            color: isPlaying
                                                ? AppColors.accentBright
                                                : Colors.white,
                                            fontSize: 13,
                                            fontWeight: isPlaying
                                                ? FontWeight.bold
                                                : FontWeight.w500,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (isPlaying)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.accent.withOpacity(
                                              0.25,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                          child: const Text(
                                            'PLAYING',
                                            style: TextStyle(
                                              color: AppColors.accent,
                                              fontSize: 9,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 0.5,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  if (ep.overview != null &&
                                      ep.overview!.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      ep.overview!,
                                      style: TextStyle(
                                        color: Colors.white.withOpacity(0.55),
                                        fontSize: 11,
                                        height: 1.3,
                                      ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );

    return GestureDetector(
      onTap: () {},
      behavior: HitTestBehavior.opaque,
      child: SafeArea(
        left: false,
        right: true,
        top: true,
        bottom: true,
        child: useLiquidGlass
            ? Theme(
                data: AppTheme.darkTheme(),
                child: LiquidGlassCard(
                  width: double.infinity,
                  borderRadius: 0,
                  blurBackdrop: true,
                  child: content,
                ),
              )
            : Container(
                width: double.infinity,
                color: AppColors.surface,
                child: content,
              ),
      ),
    );
  }
}
