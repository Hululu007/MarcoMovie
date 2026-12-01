part of 'adaptive_shell.dart';

extension _WindowsShell on _AdaptiveShellState {
  void _windowsNavigate(String page) {
    _updateWindowsState(() => _windowsPage = page);
    if (page == 'live' &&
        _liveGroups.isEmpty &&
        !_liveLoading &&
        _visibleLives.isNotEmpty) {
      _loadLivePlaylist(_selectedLiveSource.clamp(0, _visibleLives.length - 1));
    }
  }

  Widget _buildWindowsShell(BuildContext context) {
    final appearance = WindowsAppearanceScope.of(context);
    final size = MediaQuery.sizeOf(context);
    final compactRail = size.width < 940 || _windowsSidebarCollapsed;
    final stagePad = size.width >= 1360
        ? 32.0
        : (size.width >= 980 ? 24.0 : 18.0);

    final Widget activeStage = KeyedSubtree(
      key: ValueKey<String>('win-stage-$_windowsPage'),
      child: switch (_windowsPage) {
        'discover' => _windowsDiscover(stagePad),
        'live' => _windowsLive(stagePad),
        'search' => _windowsSearch(stagePad),
        'library' => _windowsLibrary(stagePad),
        'settings' => _windowsSettingsPage(stagePad),
        _ => _windowsHome(stagePad),
      },
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _showGlobalSearchSheet,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _showGlobalSearchSheet,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: WindowsBackdrop(
            child: SafeArea(
              bottom: false,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 0, 12),
                    child: _buildWindowsAppleTvSidebar(
                      context,
                      appearance: appearance,
                      compact: compactRail,
                      canToggleCollapse: size.width >= 940,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_privateSessionUnlocked)
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              stagePad,
                              6,
                              stagePad,
                              6,
                            ),
                            child: WinPanel(
                              radius: 13,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 24,
                                    height: 24,
                                    decoration: BoxDecoration(
                                      color: const Color(0x2CBF5AF2),
                                      borderRadius: BorderRadius.circular(7),
                                    ),
                                    child: const Icon(
                                      CupertinoIcons.lock_shield_fill,
                                      color: Color(0xFFD98BFF),
                                      size: 14,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    '隐私空间',
                                    style: TextStyle(
                                      color: winInk(context),
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '独立加密片源与记录，退出后立即清空内存状态',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: winMuted(context),
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  WinButton(
                                    '退出隐私空间',
                                    compact: true,
                                    icon: CupertinoIcons.lock_open,
                                    onPressed: _exitPrivacySpace,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 170),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            layoutBuilder: (currentChild, previousChildren) =>
                                Stack(
                              fit: StackFit.expand,
                              children: <Widget>[
                                ...previousChildren,
                                if (currentChild != null) currentChild,
                              ],
                            ),
                            transitionBuilder: (child, animation) {
                              return FadeTransition(
                                opacity: animation,
                                child: child,
                              );
                            },
                            child: activeStage,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWindowsAppleTvSidebar(
    BuildContext context, {
    required WindowsAppearance appearance,
    required bool compact,
    required bool canToggleCollapse,
  }) {
    final isDark = winDark(context);
    final accent = winAccent(context);
    const navItems = <(String, String, IconData, IconData)>[
      ('home', '首页', CupertinoIcons.play_rectangle, CupertinoIcons.play_rectangle_fill),
      ('discover', '发现', CupertinoIcons.compass, CupertinoIcons.compass_fill),
      ('live', '直播', CupertinoIcons.tv, CupertinoIcons.tv_fill),
      ('library', '我的', CupertinoIcons.square_stack_3d_up, CupertinoIcons.square_stack_3d_up_fill),
    ];

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      width: compact ? 76.0 : 212.0,
      child: LayoutBuilder(
        builder: (context, sideBox) {
          final renderCompact = compact || sideBox.maxWidth < 168;
          return WinFrostedSurface(
            key: const ValueKey('windows-apple-tv-sidebar'),
            radius: 18,
            blurSigma: 28,
            padding: EdgeInsets.symmetric(
              horizontal: renderCompact ? 8 : 12,
              vertical: renderCompact ? 10 : 13,
            ),
            child: Column(
              crossAxisAlignment: renderCompact
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.stretch,
              children: [
                // Brand Header & Collapse Toggle
                Row(
                  mainAxisAlignment: renderCompact
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: GestureDetector(
                        key: const ValueKey('home-brand-logo'),
                        behavior: HitTestBehavior.opaque,
                        onTap: _handleHomeLogoTap,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: renderCompact ? 2 : 4,
                              vertical: 2,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 30,
                                  height: 30,
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : const Color(0x0E0F172A),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: winSurfaceBorder(context),
                                      width: 0.6,
                                    ),
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(7.5),
                                    child: Image.asset(
                                      'assets/logo_mark.png',
                                      width: 30,
                                      height: 30,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                                if (!renderCompact) ...[
                                  const SizedBox(width: 10),
                                  Flexible(
                                    child: Text(
                                      'MarcoMovie',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: winInk(context),
                                        fontSize: 16,
                                        letterSpacing: -0.35,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (!renderCompact && canToggleCollapse)
                      Tooltip(
                        message: '收起侧边栏',
                        child: IconButton(
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          padding: EdgeInsets.zero,
                          icon: Icon(
                            CupertinoIcons.sidebar_left,
                            size: 15,
                            color: winMuted(context),
                          ),
                          onPressed: () => _updateWindowsState(
                            () => _windowsSidebarCollapsed = true,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                // Spotlight Search Pill
                Tooltip(
                  message: '搜索影片 · Ctrl+K',
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      splashFactory: NoSplash.splashFactory,
                      borderRadius: BorderRadius.circular(11),
                      onTap: _showGlobalSearchSheet,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        height: 36,
                        padding: EdgeInsets.symmetric(
                          horizontal: renderCompact ? 0 : 11,
                        ),
                        decoration: BoxDecoration(
                          color: _windowsPage == 'search'
                              ? accent.withValues(alpha: isDark ? 0.22 : 0.14)
                              : (isDark
                                  ? Colors.white.withValues(alpha: 0.065)
                                  : const Color(0x0B0F172A)),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: _windowsPage == 'search'
                                ? accent.withValues(alpha: 0.48)
                                : winSurfaceBorder(context),
                          ),
                        ),
                        child: renderCompact
                            ? Center(
                                child: Icon(
                                  CupertinoIcons.search,
                                  size: 16.5,
                                  color: _windowsPage == 'search'
                                      ? accent
                                      : winInk(context),
                                ),
                              )
                            : Row(
                                children: [
                                  Icon(
                                    CupertinoIcons.search,
                                    size: 15,
                                    color: _windowsPage == 'search'
                                        ? accent
                                        : winMuted(context),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '搜索片库',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: _windowsPage == 'search'
                                            ? winInk(context)
                                            : winMuted(context),
                                        fontSize: 12.8,
                                        fontWeight: _windowsPage == 'search'
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5.5,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? Colors.white.withValues(alpha: 0.07)
                                          : const Color(0x0F0F172A),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Text(
                                      'Ctrl K',
                                      style: TextStyle(
                                        color: winMuted(context),
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                // Primary Apple TV Cinema Navigation Items
                for (final item in navItems)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: _WindowsAppleTvNavItem(
                      label: item.$2,
                      icon: _windowsPage == item.$1 ? item.$4 : item.$3,
                      selected: _windowsPage == item.$1,
                      compact: renderCompact,
                      onTap: () => _windowsNavigate(item.$1),
                    ),
                  ),
                const Spacer(),
                // Active Source Quick Switcher Card (Wide Sidebar)
                if (!renderCompact) ...[
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      splashFactory: NoSplash.splashFactory,
                      borderRadius: BorderRadius.circular(12),
                      onTap: _showSitePickerDialog,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.05)
                              : const Color(0x080F172A),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: winSurfaceBorder(context)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: _activeSite != null
                                    ? const Color(0xFF34C759)
                                    : winMuted(context),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '当前片源',
                                    style: TextStyle(
                                      color: winMuted(context),
                                      fontSize: 10.2,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    _activeSite?.name ?? '点击选择片源',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: winInk(context),
                                      fontSize: 12.2,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              CupertinoIcons.chevron_up_chevron_down,
                              size: 12,
                              color: winMuted(context),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                // Footer Utility Bar (Appearance, Settings & Expand Rail)
                if (renderCompact)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (canToggleCollapse)
                        Tooltip(
                          message: '展开侧边栏',
                          child: IconButton(
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(
                              minWidth: 34,
                              minHeight: 32,
                            ),
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              CupertinoIcons.sidebar_left,
                              size: 16,
                              color: winMuted(context),
                            ),
                            onPressed: () => _updateWindowsState(
                              () => _windowsSidebarCollapsed = false,
                            ),
                          ),
                        ),
                      IconButton(
                        tooltip: '背景与外观 · ${appearance.label}',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 34,
                        ),
                        icon: Icon(
                          CupertinoIcons.paintbrush,
                          color: winMuted(context),
                          size: 17,
                        ),
                        onPressed: () => _updateWindowsState(() {
                          _windowsSettings = '背景与外观';
                          _windowsPage = 'settings';
                        }),
                      ),
                      IconButton(
                        tooltip: '设置',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 34,
                        ),
                        icon: Icon(
                          _windowsPage == 'settings'
                              ? CupertinoIcons.gear_solid
                              : CupertinoIcons.gear_alt,
                          color: _windowsPage == 'settings'
                              ? accent
                              : winInk(context),
                          size: 18,
                        ),
                        onPressed: () => _windowsNavigate('settings'),
                      ),
                    ],
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: Tooltip(
                          message: '设置',
                          child: _WindowsAppleTvNavItem(
                            label: '设置',
                            icon: _windowsPage == 'settings'
                                ? CupertinoIcons.gear_solid
                                : CupertinoIcons.gear_alt,
                            selected: _windowsPage == 'settings',
                            compact: false,
                            onTap: () => _windowsNavigate('settings'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: '背景与外观 · ${appearance.label}',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 34,
                          minHeight: 34,
                        ),
                        icon: Icon(
                          CupertinoIcons.paintbrush,
                          color: winMuted(context),
                          size: 16.5,
                        ),
                        onPressed: () => _updateWindowsState(() {
                          _windowsSettings = '背景与外观';
                          _windowsPage = 'settings';
                        }),
                      ),
                    ],
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _windowsHeading(String title, {List<Widget> actions = const []}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: LayoutBuilder(
            builder: (context, constraints) => Row(children: [
                  Expanded(
                      child: Text(title,
                          style: TextStyle(
                              color: winInk(context),
                              fontSize: 26,
                              letterSpacing: -0.45,
                              fontWeight: FontWeight.w700))),
                  if (actions.isNotEmpty)
                    ConstrainedBox(
                        constraints: BoxConstraints(
                            maxWidth: constraints.maxWidth * .64),
                        child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.end,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: actions))
                ])),
      );

  Widget _windowsEmpty(String title, String explanation,
          {VoidCallback? action, String button = '添加内容来源'}) =>
      Center(
          child: SingleChildScrollView(
              child: Padding(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: WinPanel(
                radius: 20,
                padding: const EdgeInsets.all(34),
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: winAccent(context).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          CupertinoIcons.film_fill,
                          color: winAccent(context),
                          size: 20,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(title,
                          style: TextStyle(
                              color: winInk(context),
                              fontSize: 24,
                              letterSpacing: -0.35,
                              fontWeight: FontWeight.w700)),
                      const SizedBox(height: 10),
                      Text(explanation,
                          style: TextStyle(
                              color: winMuted(context),
                              fontSize: 13.5,
                              height: 1.7)),
                      if (action != null) ...[
                        const SizedBox(height: 22),
                        WinButton(button,
                            selected: true,
                            icon: CupertinoIcons.plus_circle,
                            onPressed: action)
                      ],
                    ]))),
      )));

  Widget _windowsHomeSkeleton(double pad) {
    final isDark = winDark(context);
    final blockColor = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : const Color(0x0D0F172A);
    return ListView(
      padding: EdgeInsets.fromLTRB(pad, 6, pad, 24),
      children: [
        Container(
          height: 300,
          decoration: BoxDecoration(
            color: blockColor,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: winSurfaceBorder(context)),
          ),
        ),
        const SizedBox(height: 26),
        Row(
          children: [
            for (var i = 0; i < 5; i++) ...[
              if (i > 0) const SizedBox(width: 18),
              Expanded(
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: blockColor,
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _windowsHome(double pad) {
    if (_homeError != null && _windowsRecommendedVideos.isEmpty)
      return _windowsHomeError();
    if (_config == null && !_privateSessionUnlocked) return _windowsWelcome();
    if (_homeLoading && _windowsRecommendedVideos.isEmpty)
      return _windowsHomeSkeleton(pad);
    if (_windowsRecommendedVideos.isEmpty)
      return _windowsEmpty(
        _homeError == null ? '从一部影片开始' : '暂时无法加载影片',
        _homeError ?? '选择内容来源，或搜索想看的影片。',
        action: _homeError == null
            ? _showSitePickerDialog
            : _refreshCurrentHomeView,
        button: _homeError == null ? '选择片源' : '重新加载',
      );
    final history =
        _privateSessionUnlocked || !widget.storage.showContinueWatching
            ? <WatchHistoryEntry>[]
            : _cachedWatchHistory.take(3).toList();
    final showHero = widget.storage.showHeroBanner;
    final spotlightPool = _windowsRecommendedVideos
        .take(math.min(5, _windowsRecommendedVideos.length))
        .toList();
    final safeSpotlightIndex = spotlightPool.isEmpty
        ? 0
        : _windowsHeroSpotlightIndex.clamp(0, spotlightPool.length - 1);
    if (spotlightPool.isNotEmpty && !_privateSessionUnlocked) {
      final auraTarget = WindowsAmbientAura.paletteForTitle(
        spotlightPool[safeSpotlightIndex].title,
      );
      if (WindowsAmbientAura.color.value != auraTarget) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          WindowsAmbientAura.color.value = auraTarget;
        });
      }
    }

    return LayoutBuilder(builder: (context, box) {
      final contentWidth = (box.maxWidth - pad * 2).clamp(320.0, 4096.0);
      final sideHistory =
          contentWidth >= 980 && showHero && history.isNotEmpty;
      final historyWidth = contentWidth >= 1420 ? 336.0 : 304.0;
      final heroHeight = contentWidth >= 1420
          ? 344.0
          : (contentWidth >= 960 ? 308.0 : 262.0);
      final gridVideos = showHero && _windowsRecommendedVideos.length > 1
          ? _windowsRecommendedVideos.skip(1).toList()
          : _windowsRecommendedVideos;

      return ListView(
        padding: EdgeInsets.fromLTRB(pad, 6, pad, 28),
        children: [
          if (showHero && spotlightPool.isNotEmpty)
            SizedBox(
              key: const ValueKey('windows-home-hero-row'),
              height: heroHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _windowsSpotlightStage(
                      spotlightPool: spotlightPool,
                      activeIndex: safeSpotlightIndex,
                      compact: contentWidth < 680,
                    ),
                  ),
                  if (sideHistory) ...[
                    const SizedBox(width: 18),
                    SizedBox(
                      width: historyWidth,
                      child: _windowsContinueWatching(
                        history,
                        fillHeight: true,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (history.isNotEmpty && !sideHistory) ...[
            if (showHero) const SizedBox(height: 18),
            _windowsContinueWatching(history),
          ],
          if (showHero || history.isNotEmpty) const SizedBox(height: 26),
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Text(
                      '为你呈现',
                      style: TextStyle(
                        color: winInk(context),
                        fontSize: 19.5,
                        letterSpacing: -0.3,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if ((_activeSite?.name ?? '').isNotEmpty) ...[
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          _activeSite!.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: winMuted(context),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              WinButton(
                '浏览全部',
                compact: true,
                icon: CupertinoIcons.chevron_right,
                onPressed: () => _windowsNavigate('discover'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(builder: (context, grid) {
            final targetWidth = switch (widget.storage.gridDensity) {
              'comfortable' => 210.0,
              'compact' => 136.0,
              _ => 172.0,
            };
            final columns = (grid.maxWidth / targetWidth).floor().clamp(3, 12);
            const gap = 18.0;
            return Wrap(
              spacing: gap,
              runSpacing: 22,
              children: [
                for (final video in gridVideos)
                  SizedBox(
                    width: (grid.maxWidth - (columns - 1) * gap) / columns,
                    child: _windowsVideoCard(video, _activeSite!),
                  ),
              ],
            );
          }),
        ],
      );
    });
  }

  Widget _windowsContinueWatching(
    List<WatchHistoryEntry> history, {
    bool fillHeight = false,
  }) {
    final isDark = winDark(context);
    Widget buildRow(WatchHistoryEntry entry) {
      final poster = _resolveHistoryPoster(entry);
      return Material(
        color: Colors.transparent,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          borderRadius: BorderRadius.circular(12),
          onTap: () => _openSyncedMediaEntry(
            siteKey: entry.site,
            videoId: entry.id,
            title: entry.title,
            poster: poster,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: SizedBox(
                    width: 82,
                    height: 50,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        LandscapePosterImage(
                          url: poster,
                          title: _privateSessionUnlocked ? '' : entry.title,
                          allowExternalLookup: !_privateSessionUnlocked,
                          placeholder: ColoredBox(
                            color: winMuted(context).withValues(alpha: .12),
                          ),
                        ),
                        Align(
                          alignment: Alignment.bottomRight,
                          child: Container(
                            margin: const EdgeInsets.all(4),
                            width: 18,
                            height: 18,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.62),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              CupertinoIcons.play_fill,
                              size: 9,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: winInk(context),
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 2.5),
                      Text(
                        entry.episode,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: winMuted(context),
                          fontSize: 11.2,
                        ),
                      ),
                      if (entry.progressFraction > 0.01) ...[
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: entry.progressFraction,
                            minHeight: 2.8,
                            color: winAccent(context),
                            backgroundColor: isDark
                                ? Colors.white.withValues(alpha: 0.14)
                                : const Color(0x180F172A),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final items = [for (final entry in history) buildRow(entry)];
    return WinPanel(
      key: const ValueKey('windows-continue-watching-card'),
      padding: const EdgeInsets.fromLTRB(14, 10, 12, 12),
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(
              CupertinoIcons.clock,
              size: 14.5,
              color: winAccent(context),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                '最近在看',
                style: TextStyle(
                  color: winInk(context),
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            WinButton(
              '记录',
              compact: true,
              onPressed: () => _updateWindowsState(() {
                _windowsPage = 'library';
                _librarySegment = 1;
              }),
            ),
          ]),
          const SizedBox(height: 4),
          if (fillHeight)
            Expanded(
              child: Column(
                mainAxisAlignment: items.length >= 3
                    ? MainAxisAlignment.spaceEvenly
                    : MainAxisAlignment.start,
                children: items,
              ),
            )
          else
            ...items,
        ],
      ),
    );
  }

  Widget _windowsHomeError() => Center(
          child: WinPanel(
              radius: 20,
              padding: const EdgeInsets.all(28),
              child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            CupertinoIcons.exclamationmark_triangle,
            color: winMuted(context),
            size: 28,
          ),
          const SizedBox(height: 12),
          Text(
            _homeError ?? '加载失败',
            style: TextStyle(
              color: winInk(context),
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 18),
          Wrap(spacing: 10, runSpacing: 8, children: [
            WinButton('重试',
                selected: true,
                icon: CupertinoIcons.refresh,
                onPressed: _retryHomeError ?? _loadSiteHome),
            if (_activeSite != null &&
                CmsClient.needsSourceVerification(
                    _activeSite!, _homeErrorCause))
              SourceVerificationButton(
                  client: widget.client,
                  site: _activeSite!,
                  onVerified: _retryHomeError ?? _loadSiteHome),
            WinButton('切换片源', onPressed: _showSitePickerDialog),
          ]),
        ],
      )));

  /// Apple TV+ Widescreen Billboard Spotlight Stage with interactive slide
  /// switcher and unobstructed HD widescreen artwork.
  Widget _windowsSpotlightStage({
    required List<CmsVideo> spotlightPool,
    required int activeIndex,
    required bool compact,
  }) {
    final video = spotlightPool[activeIndex];
    final subtitle = [video.year, video.area, video.remarks]
        .where((s) => s.isNotEmpty)
        .join(' · ');

    return Container(
      key: const ValueKey('windows-hero-card-0'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
            color: Color(0x48000000),
            blurRadius: 30,
            spreadRadius: -2,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Material(
          color: const Color(0xFF10151F),
          child: InkWell(
            splashFactory: NoSplash.splashFactory,
            onTap: () => _openVideoDetail(_activeSite!, video),
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  child: SizedBox.expand(
                    key: ValueKey<String>('spotlight-art-${video.id}-${video.title}'),
                    child: LandscapePosterImage(
                      url: video.poster,
                      title: _privateSessionUnlocked ? '' : video.title,
                      year: video.year,
                      allowExternalLookup: !_privateSessionUnlocked,
                      blurPortraitFallback: true,
                      showRightFramedPortraitFallback: true,
                      placeholder: const ColoredBox(color: Color(0xFF141A25)),
                    ),
                  ),
                ),
                // Multi-stop Apple TV editorial vignette
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomLeft,
                      end: Alignment.topRight,
                      colors: [
                        Color(0xF0080B11),
                        Color(0xAD0B0F17),
                        Color(0x1F0B0F17),
                      ],
                      stops: [0.0, 0.50, 1.0],
                    ),
                  ),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [
                        Color(0xD8080B11),
                        Color(0x00080B11),
                      ],
                      stops: [0.0, 0.48],
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: .13),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.all(compact ? 18 : 28),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if ((_activeSite?.name ?? '').isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: .12),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: .18),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      CupertinoIcons.sparkles,
                                      size: 11,
                                      color: Color(0xFF8CC0FF),
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        '精选焦点 · ${_activeSite!.name}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Color(0xECFFFFFF),
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            const SizedBox(height: 11),
                            Text(
                              video.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: compact ? 22 : 31,
                                height: 1.15,
                                letterSpacing: -0.5,
                                fontWeight: FontWeight.w800,
                                shadows: const [
                                  Shadow(
                                    color: Color(0x8A000000),
                                    blurRadius: 16,
                                    offset: Offset(0, 3),
                                  ),
                                ],
                              ),
                            ),
                            if (subtitle.isNotEmpty) ...[
                              const SizedBox(height: 7),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xD6FFFFFF),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    splashFactory: NoSplash.splashFactory,
                                    backgroundColor: Colors.white,
                                    foregroundColor: const Color(0xFF0E141F),
                                    padding: EdgeInsets.symmetric(
                                      horizontal: compact ? 16 : 22,
                                      vertical: compact ? 10 : 12.5,
                                    ),
                                    minimumSize: const Size(0, 38),
                                    shape: const StadiumBorder(),
                                  ),
                                  onPressed: () =>
                                      _openVideoDetail(_activeSite!, video),
                                  icon: const Icon(
                                    CupertinoIcons.play_fill,
                                    size: 14,
                                  ),
                                  label: const Text(
                                    '影片详情',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (spotlightPool.length > 1 && !compact) ...[
                        const SizedBox(width: 18),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.42),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Tooltip(
                                message: '上一部焦点',
                                child: InkWell(
                                  key: const ValueKey(
                                    'windows-hero-spotlight-prev',
                                  ),
                                  splashFactory: NoSplash.splashFactory,
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () => _updateWindowsState(() {
                                    _windowsHeroSpotlightIndex =
                                        (activeIndex - 1 + spotlightPool.length) %
                                            spotlightPool.length;
                                  }),
                                  child: const Padding(
                                    padding: EdgeInsets.all(4),
                                    child: Icon(
                                      CupertinoIcons.chevron_left,
                                      size: 13,
                                      color: Colors.white70,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              for (var i = 0; i < spotlightPool.length; i++)
                                GestureDetector(
                                  onTap: () => _updateWindowsState(
                                    () => _windowsHeroSpotlightIndex = i,
                                  ),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 3,
                                    ),
                                    width: i == activeIndex ? 18 : 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: i == activeIndex
                                          ? Colors.white
                                          : Colors.white.withValues(alpha: 0.36),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                  ),
                                ),
                              const SizedBox(width: 4),
                              Tooltip(
                                message: '下一部焦点',
                                child: InkWell(
                                  key: const ValueKey(
                                    'windows-hero-spotlight-next',
                                  ),
                                  splashFactory: NoSplash.splashFactory,
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () => _updateWindowsState(() {
                                    _windowsHeroSpotlightIndex =
                                        (activeIndex + 1) % spotlightPool.length;
                                  }),
                                  child: const Padding(
                                    padding: EdgeInsets.all(4),
                                    child: Icon(
                                      CupertinoIcons.chevron_right,
                                      size: 13,
                                      color: Colors.white70,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _windowsVideoCard(
    CmsVideo video,
    CmsSite site, {
    bool landscape = false,
  }) {
    final subtitle = widget.storage.cardSubtitleMode == 'none'
        ? null
        : switch (widget.storage.cardSubtitleMode) {
            'site' => site.name,
            'year_area' => [video.year, video.area, video.tag]
                .where((s) => s.isNotEmpty)
                .join(' · '),
            _ => video.remarks.isEmpty ? site.name : video.remarks,
          };
    final badgeText = video.remarks.trim().isNotEmpty
        ? video.remarks.trim()
        : (video.year.trim().isNotEmpty ? video.year.trim() : '');
    return WinHoverPosterCard(
      aspectRatio: landscape ? 16 / 9 : 2 / 3,
      radius: 14,
      onTap: () => _openVideoDetail(site, video),
      media: PosterImage(
        url: video.poster,
        title: _privateSessionUnlocked ? '' : video.title,
        year: video.year,
        placeholder: ColoredBox(
          color: winDark(context)
              ? Colors.white.withValues(alpha: .07)
              : const Color(0xFFE6EBF2),
          child: Center(
            child: Icon(
              CupertinoIcons.film,
              color: winMuted(context).withValues(alpha: 0.55),
              size: 30,
            ),
          ),
        ),
      ),
      overlay: badgeText.isEmpty
          ? null
          : Positioned(
              top: 8,
              right: 8,
              left: 8,
              child: Align(
                alignment: Alignment.topRight,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xBA090D14),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.14),
                      width: 0.6,
                    ),
                  ),
                  child: Text(
                    badgeText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xF0FFFFFF),
                      fontSize: 10.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
      title: video.title,
      subtitle: subtitle,
    );
  }

  Widget _windowsHistoryCard(
    WatchHistoryEntry entry, {
    String? resolvedPosterOverride,
  }) {
    final resolvedPoster =
        resolvedPosterOverride ?? _resolveHistoryPoster(entry);
    final isDark = winDark(context);
    final fraction = entry.complete
        ? 1.0
        : entry.progressFraction.clamp(0.0, 1.0);
    final showProgress = entry.duration > 0 && fraction > 0.01;
    final episodeTag = entry.episode.trim().isEmpty
        ? '第 ${entry.index + 1} 集'
        : entry.episode.trim();
    final subtitle = iosHistoryCardSubtitle(entry);

    Future<void> openContextMenu(TapDownDetails details) async {
      final selected = await showWinGlassContextMenu<String>(
        context: context,
        globalPosition: details.globalPosition,
        items: const <WinContextMenuItem<String>>[
          WinContextMenuItem<String>(
            value: 'resume',
            label: '继续播放',
            icon: CupertinoIcons.play_fill,
          ),
          WinContextMenuItem<String>(
            value: 'delete',
            label: '删除记录',
            icon: CupertinoIcons.trash,
            destructive: true,
          ),
        ],
      );
      if (!mounted) return;
      if (selected == 'resume') {
        _openSyncedMediaEntry(
          siteKey: entry.site,
          videoId: entry.id,
          title: entry.title,
          poster: resolvedPoster,
        );
      } else if (selected == 'delete') {
        await _deleteWindowsHistoryEntryWithUndo(entry);
      }
    }

    return WinHoverPosterCard(
      aspectKey: ValueKey('win-hist-poster-aspect-${entry.site}-${entry.id}'),
      aspectRatio: 2 / 3,
      radius: 15,
      showHoverPlayBadge: false,
      onSecondaryTapDown: openContextMenu,
      onTap: () => _openSyncedMediaEntry(
        siteKey: entry.site,
        videoId: entry.id,
        title: entry.title,
        poster: resolvedPoster,
      ),
      media: PosterImage(
        url: resolvedPoster,
        title: entry.title,
        placeholder: ColoredBox(
          color: isDark
              ? Colors.white.withValues(alpha: .07)
              : const Color(0xFFE5E9F0),
          child: Center(
            child: Icon(
              CupertinoIcons.film,
              size: 28,
              color: winMuted(context).withValues(alpha: .45),
            ),
          ),
        ),
      ),
      overlay: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: 8,
            right: 8,
            child: Tooltip(
              message: '删除这条观看记录',
              child: Material(
                color: Colors.black.withValues(alpha: 0.52),
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey('win-hist-delete-${entry.site}-${entry.id}'),
                  splashFactory: NoSplash.splashFactory,
                  onTap: () => _deleteWindowsHistoryEntryWithUndo(entry),
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(
                      CupertinoIcons.xmark,
                      size: 11.5,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    Color(0x00000000),
                    Color(0xA6080B11),
                    Color(0xE8080B11),
                  ],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 26, 10, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              entry.complete ? '$episodeTag · 已看完' : episodeTag,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.6,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          width: 25,
                          height: 25,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.92),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            CupertinoIcons.play_fill,
                            size: 11,
                            color: Color(0xFF101826),
                          ),
                        ),
                      ],
                    ),
                    if (showProgress) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: fraction,
                          minHeight: 3.0,
                          color: const Color(0xFF6FA8FF),
                          backgroundColor: Colors.white.withValues(alpha: 0.22),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      title: entry.title,
      subtitle: subtitle,
    );
  }

  static const double _windowsDiscoverAutoLoadThreshold = 420.0;

  bool get _canWindowsDiscoverAutoLoadMore =>
      _windowsPage == 'discover' &&
      _activeSite != null &&
      !_homeLoading &&
      !_loadingMore &&
      !_autoPagingScheduled &&
      _homeError == null &&
      _loadMoreError == null &&
      _currentPage < _pageCount;

  void _scheduleWindowsDiscoverAutoLoadMore() {
    if (!_canWindowsDiscoverAutoLoadMore) return;
    final expectedSiteKey = _activeSite?.key;
    final expectedHomeEpoch = _homeEpoch;
    final expectedCategoryEpoch = _categoryEpoch;
    final nextPage = _currentPage + 1;
    _autoPagingScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _autoPagingScheduled = false;
      if (!mounted ||
          !_canWindowsDiscoverAutoLoadMore ||
          _activeSite?.key != expectedSiteKey ||
          _homeEpoch != expectedHomeEpoch ||
          _categoryEpoch != expectedCategoryEpoch ||
          _currentPage + 1 != nextPage) {
        return;
      }
      unawaited(_reloadFilteredListing(page: nextPage));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _handleWindowsDiscoverScrollNotification(
    ScrollNotification notification,
  ) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }
    final scrollingDown = switch (notification) {
      ScrollUpdateNotification(:final scrollDelta) => (scrollDelta ?? 0) > 0,
      OverscrollNotification(:final overscroll) => overscroll > 0,
      _ => false,
    };
    if (scrollingDown &&
        notification.metrics.extentAfter < _windowsDiscoverAutoLoadThreshold) {
      _scheduleWindowsDiscoverAutoLoadMore();
    }
    return false;
  }

  void _handleWindowsDiscoverPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy <= 0) return;
    if (!_windowsDiscoverScrollController.hasClients ||
        _windowsDiscoverScrollController.positions.length != 1) {
      return;
    }
    final pos = _windowsDiscoverScrollController.position;
    if (pos.extentAfter <= _windowsDiscoverAutoLoadThreshold) {
      _scheduleWindowsDiscoverAutoLoadMore();
    }
  }

  Widget _windowsDiscover(double pad) {
    final activeFilterCount = _currentFilter.activeDimensionCount +
        (_filterSubCategoryId.isNotEmpty ? 1 : 0);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerSignal: _handleWindowsDiscoverPointerSignal,
      child: NotificationListener<ScrollNotification>(
        onNotification: _handleWindowsDiscoverScrollNotification,
        child: CustomScrollView(
          key: const PageStorageKey('windows-discover-list'),
          controller: _windowsDiscoverScrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, 8, pad, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _windowsHeading('发现', actions: [
                      Tooltip(
                          message: _activeSite?.name ?? '选择片源',
                          child: WinButton(_activeSite?.name ?? '选择片源',
                              compact: true,
                              onPressed: _showSitePickerDialog,
                              icon: CupertinoIcons.chevron_down)),
                      if ((_config?.depots ?? []).isNotEmpty)
                        WinButton('切换仓库',
                            compact: true, onPressed: _showDepotPickerDialog)
                    ]),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        WinSegmentedBar<String>(
                          selected: _primaryTab,
                          onSelect: _selectPrimaryTab,
                          items: const [
                            ('recommend', '全部', null),
                            ('movie', '电影', null),
                            ('series', '剧集', null),
                            ('variety', '综艺', null),
                            ('anime', '动漫', null),
                          ],
                        ),
                        WinButton(
                            activeFilterCount > 0
                                ? '筛选 · $activeFilterCount'
                                : '筛选',
                            compact: true,
                            selected: _filterExpanded || activeFilterCount > 0,
                            icon: CupertinoIcons.slider_horizontal_3,
                            onPressed: () => _updateWindowsState(
                                () => _filterExpanded = !_filterExpanded)),
                        WinButton('刷新',
                            compact: true,
                            icon: CupertinoIcons.refresh,
                            onPressed: _refreshCurrentHomeView),
                      ],
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: _filterExpanded
                          ? Padding(
                              padding: const EdgeInsets.only(top: 14),
                              child: _windowsFilterPanel(),
                            )
                          : const SizedBox.shrink(),
                    ),
                    const SizedBox(height: 20),
                    if (_homeLoading)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                minHeight: 2.5,
                                color: winAccent(context),
                                backgroundColor:
                                    winMuted(context).withValues(alpha: .12),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              activeFilterCount > 0
                                  ? '正在按筛选条件加载影片…'
                                  : '正在加载片库…',
                              style: TextStyle(
                                  color: winMuted(context), fontSize: 12.5),
                            ),
                          ],
                        ),
                      ),
                    if (_homeError != null) _windowsHomeError(),
                  ],
                ),
              ),
            ),
            if (_activeSite != null && _homeVideos.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: pad),
                sliver: SliverLayoutBuilder(builder: (_, constraints) {
                  final extent = switch (widget.storage.gridDensity) {
                    'compact' => 148.0,
                    'comfortable' => 236.0,
                    _ => 186.0
                  };
                  final count =
                      (constraints.crossAxisExtent / extent).floor().clamp(2, 9);
                  const gap = 20.0;
                  final cardWidth = math.max(
                    0.0,
                    (constraints.crossAxisExtent - (count - 1) * gap) / count,
                  );
                  final rowCount = (_homeVideos.length + count - 1) ~/ count;
                  return SliverIgnorePointer(
                    ignoring: _homeLoading,
                    sliver: SliverAnimatedOpacity(
                      duration: const Duration(milliseconds: 160),
                      opacity: _homeLoading ? 0.38 : 1.0,
                      sliver: SliverList.builder(
                        itemCount: rowCount,
                        itemBuilder: (_, rowIndex) {
                          final start = rowIndex * count;
                          final end =
                              math.min(start + count, _homeVideos.length);
                          return Padding(
                            padding: EdgeInsets.only(
                                bottom: rowIndex < rowCount - 1 ? 24 : 0),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (var i = start; i < end; i++) ...[
                                  if (i > start) const SizedBox(width: gap),
                                  SizedBox(
                                    width: cardWidth,
                                    child: _windowsVideoCard(
                                        _homeVideos[i], _activeSite!),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  );
                }),
              ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, 0, pad, 30),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!_homeLoading &&
                        _homeError == null &&
                        _homeVideos.isEmpty &&
                        _config != null)
                      _windowsEmpty(
                          '没有符合筛选条件的影片', '试试调整地区/年份组合，或切换其他分类片源。',
                          button: '清除筛选', action: () {
                        _updateWindowsState(() {
                          _primaryTab = 'recommend';
                          _filterSubCategoryId = '';
                          _filterGenreLabel = '';
                          _filterArea = '';
                          _filterYear = '';
                        });
                        _reloadFilteredListing(page: 1);
                      }),
                    if (_loadingMore)
                      Padding(
                        key: const ValueKey('windows-discover-loading-more'),
                        padding: const EdgeInsets.only(top: 24),
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: winAccent(context),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                '正在加载更多…',
                                style: TextStyle(
                                  color: winMuted(context),
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else if (_loadMoreError != null &&
                        _currentPage < _pageCount)
                      Padding(
                        key: const ValueKey('windows-discover-load-more-error'),
                        padding: const EdgeInsets.only(top: 20),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _loadMoreError!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: winMuted(context),
                                  fontSize: 12.5,
                                ),
                              ),
                              const SizedBox(height: 10),
                              WinButton(
                                '重试加载更多',
                                icon: CupertinoIcons.refresh,
                                onPressed: () => _reloadFilteredListing(
                                  page: _currentPage + 1,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (_config == null) _windowsWelcome(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _windowsFilterPanel() {
    final subCats = CmsParser.subCategoriesForPrimaryTab(
      _categories,
      _primaryTab,
    );
    final selectedSubCatName = subCats
        .where((c) => c.id == _filterSubCategoryId)
        .map((c) => c.name.trim())
        .firstOrNull;
    final activeLabels = <String>[
      if (selectedSubCatName != null && selectedSubCatName.isNotEmpty)
        selectedSubCatName,
      if (_filterGenreLabel.isNotEmpty) _filterGenreLabel,
      if (_filterArea.isNotEmpty) _filterArea,
      if (_filterYear.isNotEmpty) _filterYear,
    ];
    final hasAnyFilter = activeLabels.isNotEmpty;
    final accent = winAccent(context);
    final isDark = winDark(context);

    return WinPanel(
      key: const ValueKey('windows-filter-panel'),
      padding: const EdgeInsets.fromLTRB(20, 15, 20, 16),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                CupertinoIcons.slider_horizontal_3,
                color: accent,
                size: 15,
              ),
              const SizedBox(width: 8),
              Text(
                '片库筛选',
                style: TextStyle(
                  color: winInk(context),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Expanded(
                child: activeLabels.isEmpty
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(left: 12, right: 12),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: accent.withValues(
                                alpha: isDark ? 0.16 : 0.10,
                              ),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: accent.withValues(
                                  alpha: isDark ? 0.36 : 0.25,
                                ),
                              ),
                            ),
                            child: Text(
                              activeLabels.join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: accent,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
              if (hasAnyFilter) ...[
                TextButton(
                  key: const ValueKey('windows-filter-reset'),
                  onPressed: () {
                    _updateWindowsState(() {
                      _filterSubCategoryId = '';
                      _filterGenreLabel = '';
                      _filterArea = '';
                      _filterYear = '';
                    });
                    _reloadFilteredListing(page: 1);
                  },
                  style: TextButton.styleFrom(
                    splashFactory: NoSplash.splashFactory,
                    foregroundColor: accent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: const Size(0, 28),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text(
                    '重置筛选',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 4),
              ],
              TextButton.icon(
                onPressed: () => _updateWindowsState(() {
                  _filterExpanded = false;
                }),
                style: TextButton.styleFrom(
                  splashFactory: NoSplash.splashFactory,
                  foregroundColor: winMuted(context),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: const Size(0, 28),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: const Icon(CupertinoIcons.chevron_up, size: 12.5),
                label: const Text('收起', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Divider(
              height: 1,
              color: winSurfaceBorder(context),
            ),
          ),
          if (subCats.isNotEmpty) ...[
            _windowsFilterDimensionRow(
              key: const ValueKey('windows-filter-row-category'),
              label: '分类',
              chips: [
                _windowsFilterChip(
                  label: '全部',
                  selected: _filterSubCategoryId.isEmpty,
                  onTap: () {
                    _updateWindowsState(() => _filterSubCategoryId = '');
                    _reloadFilteredListing(page: 1);
                  },
                ),
                for (final cat in subCats)
                  _windowsFilterChip(
                    label: cat.name,
                    selected: _filterSubCategoryId == cat.id,
                    onTap: () {
                      _updateWindowsState(() => _filterSubCategoryId = cat.id);
                      _reloadFilteredListing(page: 1);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          _windowsFilterDimensionRow(
            key: const ValueKey('windows-filter-row-genre'),
            label: '类型',
            chips: [
              _windowsFilterChip(
                label: '全部',
                selected: _filterGenreLabel.isEmpty,
                onTap: () {
                  _updateWindowsState(() => _filterGenreLabel = '');
                  _reloadFilteredListing(page: 1);
                },
              ),
              for (final genre in CmsParser.fallbackGenreTags)
                _windowsFilterChip(
                  label: genre,
                  selected: _filterGenreLabel == genre,
                  onTap: () {
                    _updateWindowsState(() => _filterGenreLabel = genre);
                    _reloadFilteredListing(page: 1);
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
          _windowsFilterDimensionRow(
            key: const ValueKey('windows-filter-row-area'),
            label: '地区',
            chips: [
              for (final area in CmsParser.filterAreas)
                _windowsFilterChip(
                  label: area,
                  selected: (_filterArea.isEmpty && area == '全部') ||
                      _filterArea == area,
                  onTap: () {
                    _updateWindowsState(
                      () => _filterArea = area == '全部' ? '' : area,
                    );
                    _reloadFilteredListing(page: 1);
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
          _windowsFilterDimensionRow(
            key: const ValueKey('windows-filter-row-year'),
            label: '年份',
            chips: [
              for (final yr in CmsParser.filterYears)
                _windowsFilterChip(
                  label: yr,
                  selected: (_filterYear.isEmpty && yr == '全部') ||
                      _filterYear == yr,
                  onTap: () {
                    _updateWindowsState(
                      () => _filterYear = yr == '全部' ? '' : yr,
                    );
                    _reloadFilteredListing(page: 1);
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _windowsFilterDimensionRow({
    Key? key,
    required String label,
    required List<Widget> chips,
  }) {
    return Row(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 52,
          height: 28,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              label,
              style: TextStyle(
                color: winMuted(context),
                fontSize: 12.2,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        Expanded(
          child: Wrap(
            alignment: WrapAlignment.start,
            spacing: 7,
            runSpacing: 7,
            children: chips,
          ),
        ),
      ],
    );
  }

  Widget _windowsFilterChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final isDark = winDark(context);
    final accent = winAccent(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        splashFactory: NoSplash.splashFactory,
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        hoverColor: selected
            ? accent.withValues(alpha: 0.92)
            : (isDark
                ? Colors.white.withValues(alpha: 0.08)
                : const Color(0x120F172A)),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 130),
          constraints: const BoxConstraints(minHeight: 28),
          padding: const EdgeInsets.symmetric(horizontal: 11.5, vertical: 5),
          decoration: BoxDecoration(
            color: selected
                ? accent
                : (isDark
                    ? Colors.white.withValues(alpha: 0.045)
                    : const Color(0x080F172A)),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? accent : winSurfaceBorder(context),
              width: 0.9,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : winInk(context),
              fontSize: 12.2,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              height: 1.2,
            ),
          ),
        ),
      ),
    );
  }

  Widget _windowsLibrary(double pad) {
    final segment =
        _privateSessionUnlocked && _librarySegment == 2 ? 0 : _librarySegment;
    final history =
        _privateSessionUnlocked ? <WatchHistoryEntry>[] : _cachedWatchHistory;
    final favorites = segment == 0
        ? widget.storage.getFavorites(forPrivate: _privateSessionUnlocked)
        : const <FavoriteEntry>[];
    Map<String, String>? historyPosterById;
    Map<String, String>? historyPosterByTitle;
    if (segment == 1 && history.any((e) => e.poster.trim().isEmpty)) {
      historyPosterById = <String, String>{};
      historyPosterByTitle = <String, String>{};
      for (final f in widget.storage.getFavorites()) {
        final p = f.poster.trim();
        if (p.isEmpty) continue;
        historyPosterById.putIfAbsent(f.id, () => p);
        historyPosterByTitle.putIfAbsent(f.title, () => p);
      }
      for (final v in _homeVideos) {
        final p = v.poster.trim();
        if (p.isEmpty) continue;
        historyPosterById[v.id] = p;
        historyPosterByTitle[v.title] = p;
      }
    }
    return Padding(
        padding: EdgeInsets.fromLTRB(pad, 8, pad, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _windowsHeading('我的', actions: [
            if (!_privateSessionUnlocked &&
                AiLabPasscodeStore.instance.isUnlocked)
              WinButton('AI 为你挑片',
                  key: const ValueKey('windows-ai-picks-btn'),
                  compact: true,
                  icon: CupertinoIcons.sparkles,
                  onPressed: _openWindowsAiPicksDialog),
            if (!_privateSessionUnlocked)
              WinButton('多端同步',
                  compact: true,
                  icon: CupertinoIcons.cloud,
                  onPressed: _openCloudSyncCenter)
          ]),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              WinSegmentedBar<int>(
                selected: segment,
                onSelect: (next) =>
                    _updateWindowsState(() => _librarySegment = next),
                items: [
                  const (1, '继续观看', CupertinoIcons.play_circle),
                  const (0, '收藏', CupertinoIcons.heart),
                  if (!_privateSessionUnlocked)
                    const (2, '下载', CupertinoIcons.arrow_down_circle),
                ],
              ),
              if (segment == 1 && history.isNotEmpty)
                WinButton('管理记录',
                    compact: true,
                    icon: CupertinoIcons.slider_horizontal_3,
                    onPressed: _showWatchHistorySheet),
              if (segment == 2 && DownloadService.instance.canOpenFolder)
                WinButton('打开文件夹',
                    compact: true,
                    icon: CupertinoIcons.folder,
                    onPressed: DownloadService.instance.openFolder),
            ],
          ),
          const SizedBox(height: 22),
          Expanded(
              child: segment == 2
                  ? _windowsDownloads()
                  : LayoutBuilder(builder: (ctx, box) {
                      final isHistory = segment == 1;
                      final itemCount =
                          isHistory ? history.length : favorites.length;
                      if (itemCount == 0) {
                        return _windowsEmpty(
                            isHistory ? '还没有观看记录' : '收藏喜欢的影片',
                            '找到一部喜欢的影片，开始观看或加入收藏。',
                            action: () => _windowsNavigate('discover'),
                            button: '去发现');
                      }
                      final textScale = MediaQuery.textScalerOf(ctx)
                          .scale(1.0)
                          .clamp(1.0, 1.6);
                      final int count;
                      final double crossSpacing;
                      final double mainSpacing;
                      final double mediaHeight;
                      final double mainAxisExtent;
                      if (isHistory) {
                        // 2:3 vertical cinema poster wall for Continue Watching
                        count = (box.maxWidth / 205).floor().clamp(3, 7);
                        crossSpacing = 18.0;
                        mainSpacing = 22.0;
                        final tileWidth =
                            (box.maxWidth - (count - 1) * crossSpacing) / count;
                        mediaHeight = tileWidth * 1.5;
                        mainAxisExtent = mediaHeight + 58.0 * textScale;
                      } else {
                        count = (box.maxWidth / 310).floor().clamp(2, 5);
                        crossSpacing = 22.0;
                        mainSpacing = 22.0;
                        final tileWidth =
                            (box.maxWidth - (count - 1) * crossSpacing) / count;
                        mediaHeight = tileWidth * 9 / 16;
                        mainAxisExtent = mediaHeight + 54.0 * textScale;
                      }
                      return GridView.builder(
                        key: PageStorageKey<String>(
                          isHistory
                              ? 'windows-library-history'
                              : 'windows-library-favorites',
                        ),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: count,
                          crossAxisSpacing: crossSpacing,
                          mainAxisSpacing: mainSpacing,
                          mainAxisExtent: mainAxisExtent,
                        ),
                        itemCount: itemCount,
                        itemBuilder: (itemCtx, index) {
                          if (isHistory) {
                            final item = history[index];
                            final directPoster = item.poster.trim();
                            final resolvedPoster = directPoster.isNotEmpty
                                ? directPoster
                                : (historyPosterById?[item.id] ??
                                    historyPosterByTitle?[item.title] ??
                                    '');
                            return KeyedSubtree(
                              key: ValueKey('win-hist-${item.site}-${item.id}'),
                              child: _windowsHistoryCard(
                                item,
                                resolvedPosterOverride: resolvedPoster,
                              ),
                            );
                          }
                          final f = favorites[index];
                          return KeyedSubtree(
                            key: ValueKey('win-fav-${f.site}-${f.id}'),
                            child: _windowsFavoriteCard(f),
                          );
                        },
                      );
                    })),
        ]));
  }

  Widget _windowsFavoriteCard(FavoriteEntry f) => WinHoverPosterCard(
        aspectRatio: 16 / 9,
        radius: 15,
        onTap: () => _openSyncedMediaEntry(
            siteKey: f.site,
            videoId: f.id,
            title: f.title,
            poster: f.poster),
        media: PosterImage(
          url: f.poster,
          title: _privateSessionUnlocked ? '' : f.title,
          placeholder: ColoredBox(
            color: winDark(context)
                ? Colors.white.withValues(alpha: 0.07)
                : const Color(0xFFE5E9F0),
            child: Center(
              child: Icon(
                CupertinoIcons.film,
                color: winMuted(context).withValues(alpha: 0.5),
                size: 28,
              ),
            ),
          ),
        ),
        title: f.title,
        trailingFooter: Tooltip(
          message: '取消收藏',
          child: InkWell(
            splashFactory: NoSplash.splashFactory,
            borderRadius: BorderRadius.circular(999),
            onTap: () async {
              await widget.storage.toggleFavorite(
                CmsSite(
                  key: f.site,
                  name: '',
                  type: 0,
                  api: '',
                  isPrivate: _privateSessionUnlocked,
                ),
                CmsVideo(id: f.id, title: f.title, poster: f.poster),
              );
              if (mounted) _updateWindowsState(() {});
            },
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                CupertinoIcons.heart_fill,
                color: const Color(0xFFFF5A6E),
                size: 15.5,
              ),
            ),
          ),
        ),
      );

  Widget _windowsDownloads() => AnimatedBuilder(
      animation: DownloadService.instance,
      builder: (context, _) {
        final service = DownloadService.instance;
        if (service.isInitializing) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CupertinoActivityIndicator(radius: 12),
                const SizedBox(height: 12),
                Text(
                  '正在恢复下载队列…',
                  style: TextStyle(color: winMuted(context)),
                ),
              ],
            ),
          );
        }
        if (!service.isReady) {
          return _windowsEmpty('下载暂时不可用', '无法打开下载目录，请检查磁盘权限后重新启动应用。');
        }
        final tasks = service.tasks;
        if (tasks.isEmpty) {
          return _windowsEmpty('还没有下载任务', '在影片详情中选择下载，完成后就可以离线观看。');
        }
        final active = service.activeCount;
        final hasPaused =
            tasks.any((t) => t.status == DownloadStatus.paused);
        return Column(children: [
          if (active > 0 || hasPaused)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(children: [
                Expanded(
                    child: Text(active > 0 ? '$active 个任务进行中' : '下载已暂停',
                        style: TextStyle(
                            color: winMuted(context), fontSize: 13))),
                WinButton(active > 0 ? '全部暂停' : '全部继续',
                    compact: true,
                    onPressed:
                        active > 0 ? service.pauseAll : service.resumeAll),
              ]),
            ),
          Expanded(
              child: ListView.separated(
                  key: const PageStorageKey<String>('windows-library-downloads'),
                  itemCount: tasks.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, i) {
                    final t = tasks[i];
                    final done = t.status == DownloadStatus.completed;
                    final resume = t.status == DownloadStatus.paused ||
                        t.status == DownloadStatus.failed;
                    return KeyedSubtree(
                      key: ValueKey('win-dl-${t.id}'),
                      child: WinPanel(
                        radius: 15,
                        padding: const EdgeInsets.all(14),
                        child: Row(children: [
                          ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: SizedBox(
                                  width: 128,
                                  height: 74,
                                  child: PosterImage(
                                      url: t.poster,
                                      title: t.title,
                                      placeholder: ColoredBox(
                                          color: winMuted(context)
                                              .withValues(alpha: 0.12))))),
                          const SizedBox(width: 18),
                          Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                Text(t.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: winInk(context),
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600)),
                                const SizedBox(height: 5),
                                Text(
                                    '${t.episodeName} · ${DownloadService.statusLabel(t)}',
                                    style: TextStyle(
                                        color: winMuted(context), fontSize: 12)),
                                const SizedBox(height: 11),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(999),
                                  child: LinearProgressIndicator(
                                    value: t.progress.clamp(0, 1),
                                    minHeight: 3.5,
                                    color: done
                                        ? const Color(0xFF34C759)
                                        : winAccent(context),
                                    backgroundColor:
                                        winMuted(context).withValues(alpha: 0.15),
                                  ),
                                ),
                              ])),
                          const SizedBox(width: 16),
                          WinButton(
                              done
                                  ? '播放'
                                  : resume
                                      ? '继续'
                                      : '暂停',
                              compact: true,
                              selected: done,
                              onPressed: done
                                  ? () => _playDownloaded(t)
                                  : resume
                                      ? () => service.resume(t.id)
                                      : () => service.pause(t.id)),
                          const SizedBox(width: 4),
                          IconButton(
                              tooltip: '删除下载',
                              onPressed: () => _confirmDeleteDownload(t),
                              icon: Icon(CupertinoIcons.trash,
                                  size: 16.5, color: winMuted(context)))
                        ]),
                      ),
                    );
                  })),
          if (service.rootPath.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('保存位置：${service.rootPath}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: winMuted(context), fontSize: 12)),
              ),
            ),
        ]);
      });

  void _windowsPlayChannel(LiveChannel channel, [int line = 0]) {
    if (channel.urls.isEmpty) return;
    _updateWindowsState(() {
      _windowsLiveChannel = channel;
      _windowsLiveLine = line;
      _windowsLiveRevision++;
    });
  }

  Widget _windowsLive(double pad) {
    final sources = _visibleLives;
    if (sources.isEmpty)
      return _windowsEmpty('添加你的直播频道', '支持独立导入 M3U / TXT 直播源，自动归类、测速并匹配台标。',
          action: () => _showStandaloneLiveImportSheet());
    final displayGroups = _displayLiveGroups;
    final query = _liveSearchQuery.trim().toLowerCase();
    final channels = <LiveChannel>[
      for (var i = 0; i < displayGroups.length; i++)
        if (query.isNotEmpty ||
            _selectedLiveGroup < 0 ||
            i == _selectedLiveGroup)
          for (final channel in displayGroups[i].channels)
            if (query.isEmpty ||
                channel.name.toLowerCase().contains(query) ||
                displayGroups[i].name.toLowerCase().contains(query))
              channel,
    ];
    final selected = _windowsLiveChannel;
    final isDark = winDark(context);
    final player = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x48000000),
            blurRadius: 28,
            spreadRadius: -2,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(19),
        child: ColoredBox(
          color: const Color(0xFF080B11),
          child: selected == null
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment(0, -0.2),
                          radius: 1.05,
                          colors: [
                            Color(0xFF152236),
                            Color(0xFF080B11),
                          ],
                        ),
                      ),
                    ),
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 54,
                            height: 54,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.14),
                              ),
                            ),
                            child: const Icon(
                              CupertinoIcons.tv_fill,
                              color: Color(0xCCFFFFFF),
                              size: 24,
                            ),
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            '选择右侧频道，开始观看',
                            style: TextStyle(
                              color: Color(0xE0FFFFFF),
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 5),
                          const Text(
                            '支持多线路智能切源与一键展开全屏影院',
                            style: TextStyle(
                              color: Color(0x8AFFFFFF),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : LayoutBuilder(
                  builder: (context, box) => MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                          size: box.biggest, padding: EdgeInsets.zero),
                      child: PlayerScreen(
                          key: ValueKey('live-$_windowsLiveRevision'),
                          site: sources[_selectedLiveSource.clamp(
                                  0, sources.length - 1)]
                              .playbackSite,
                          video: CmsVideo(
                              id: selected.name,
                              title: selected.name,
                              lines: [
                                CmsLine(
                                    name: selected.group,
                                    episodes: selected.episodes)
                              ]),
                          initialLineIndex: 0,
                          initialEpisodeIndex: _windowsLiveLine,
                          storage: widget.storage,
                          isLive: true,
                          liveGroups: displayGroups,
                          initialLiveChannel: selected,
                          embedded: true,
                          debugPlayer: widget.debugPlayerFactoryForTest
                              ?.call(embedded: true),
                          debugVideoSurface: widget.debugVideoSurfaceForTest,
                          onEmbeddedClose: () => _updateWindowsState(
                              () => _windowsLiveChannel = null),
                          onEmbeddedExpandWithState: (state) {
                            final targetChannel =
                                state.liveChannel ?? selected;
                            final maxLine = targetChannel.urls.isEmpty
                                ? 0
                                : targetChannel.urls.length - 1;
                            final targetLine =
                                state.episodeIndex.clamp(0, maxLine);
                            _updateWindowsState(() {
                              _windowsLiveChannel = null;
                              _windowsLiveLine = targetLine;
                            });
                            _openLiveChannelStream(
                                sources, targetChannel, targetLine);
                          }))),
        ),
      ),
    );

    final list = WinPanel(
        radius: 18,
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.055)
                  : const Color(0x0A0F172A),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: winSurfaceBorder(context)),
            ),
            child: TextField(
                controller: _liveSearchController,
                style: TextStyle(color: winInk(context), fontSize: 13),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: '搜索全部频道',
                  hintStyle: TextStyle(color: winMuted(context), fontSize: 12.5),
                  prefixIcon: Icon(
                    CupertinoIcons.search,
                    size: 15,
                    color: winMuted(context),
                  ),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 26,
                    minHeight: 36,
                  ),
                  border: InputBorder.none,
                ),
                onChanged: (v) {
                  if (_liveSearchController.value.isComposingRangeValid) return;
                  _updateWindowsState(() => _liveSearchQuery = v);
                },
                onSubmitted: (v) =>
                    _updateWindowsState(() => _liveSearchQuery = v)),
          ),
          const SizedBox(height: 10),
          if (_liveLoading)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  minHeight: 2,
                  color: winAccent(context),
                ),
              ),
            ),
          Expanded(
              child: channels.isEmpty
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_liveError ?? (_liveLoading ? '正在加载频道…' : '没有匹配频道'),
                          style: TextStyle(color: winMuted(context))),
                      const SizedBox(height: 10),
                      WinButton(_liveError == null ? '清除搜索' : '重新加载',
                          compact: true,
                          onPressed: () {
                        if (_liveError != null) {
                          _loadLivePlaylist(_selectedLiveSource);
                        } else {
                          _updateWindowsState(() {
                            _liveSearchController.clear();
                            _liveSearchQuery = '';
                            _selectedLiveGroup = -1;
                          });
                        }
                      }),
                    ]))
                  : ListView.builder(
                      key: const PageStorageKey('windows-live-channels'),
                      itemCount: channels.length,
                      itemBuilder: (_, i) {
                        final ch = channels[i];
                        final speedBadge = LiveHealthVisual.badgeText(ch);
                        return _WindowsLiveChannelRow(
                          channel: ch,
                          selected: ch == selected,
                          speedBadge: speedBadge,
                          onTap: () => _windowsPlayChannel(ch),
                          onSelectRoute: ch.urls.length <= 1
                              ? null
                              : (pos) async {
                                  final picked =
                                      await showWinGlassContextMenu<int>(
                                    context: context,
                                    globalPosition: pos,
                                    items: [
                                      for (var line = 0;
                                          line < ch.urls.length;
                                          line++)
                                        WinContextMenuItem<int>(
                                          value: line,
                                          icon: CupertinoIcons.antenna_radiowaves_left_right,
                                          label: line < ch.episodes.length &&
                                                  ch.episodes[line].name
                                                      .isNotEmpty
                                              ? ch.episodes[line].name
                                              : '线路 ${line + 1}',
                                        ),
                                    ],
                                  );
                                  if (picked != null && mounted) {
                                    _windowsPlayChannel(ch, picked);
                                  }
                                },
                        );
                      })),
        ]));
    return Padding(
        padding: EdgeInsets.fromLTRB(pad, 8, pad, 20),
        child: Column(children: [
          _windowsHeading('直播', actions: [
            WinButton('独立导入',
                compact: true,
                icon: CupertinoIcons.plus_circle,
                onPressed: () => _showStandaloneLiveImportSheet()),
            if (_liveGroups.isNotEmpty)
              WinButton(_liveProbing ? '停止测速' : '测速归类',
                  compact: true,
                  icon: CupertinoIcons.speedometer,
                  selected: _liveProbing,
                  onPressed: _probeCurrentLiveGroups),
            WinButton('管理来源',
                compact: true,
                icon: CupertinoIcons.slider_horizontal_3,
                onPressed: _showLiveSourceManagerSheet),
          ]),
          if (sources.length > 1) ...[
            SizedBox(
                height: 38,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: sources.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (_, i) => ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 180),
                    child: WinButton(
                      sources[i].name,
                      compact: true,
                      selected: i == _selectedLiveSource,
                      onPressed: () => _loadLivePlaylist(i),
                    ),
                  ),
                )),
            const SizedBox(height: 8),
          ],
          SizedBox(
              height: 38,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: WinButton('全部',
                      compact: true,
                      selected: _selectedLiveGroup < 0,
                      onPressed: () =>
                          _updateWindowsState(() => _selectedLiveGroup = -1)),
                ),
                for (int i = 0; i < displayGroups.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: WinButton(
                        '${displayGroups[i].name} (${displayGroups[i].channels.length})',
                        compact: true,
                        selected: _selectedLiveGroup == i,
                        onPressed: () =>
                            _updateWindowsState(() => _selectedLiveGroup = i)),
                  ),
              ])),
          const SizedBox(height: 14),
          Expanded(
              child: LayoutBuilder(
                  builder: (_, box) => box.maxWidth >= 860
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                              Expanded(child: player),
                              const SizedBox(width: 18),
                              SizedBox(width: 316, child: list)
                            ])
                      : SingleChildScrollView(
                          child: Column(children: [
                          SizedBox(
                              height: (box.maxWidth * 9 / 16).clamp(180, 340),
                              child: player),
                          const SizedBox(height: 12),
                          SizedBox(height: 360, child: list)
                        ])))),
        ]));
  }

  Widget _windowsSettingsPage(double pad) {
    const tabs = <(String, IconData)>[
      ('背景与外观', CupertinoIcons.paintbrush),
      ('首页与排版', CupertinoIcons.rectangle_3_offgrid),
      ('播放', CupertinoIcons.play_circle),
      ('内容来源', CupertinoIcons.layers_alt),
      ('账号', CupertinoIcons.cloud),
      ('同步与备份', CupertinoIcons.arrow_2_circlepath),
      ('更多设置', CupertinoIcons.slider_horizontal_3),
      ('AI 实验室', CupertinoIcons.sparkles),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, 8, pad, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _windowsHeading('设置', actions: [
            WinButton(
              '联系与反馈',
              key: const ValueKey('windows-settings-contact-header-btn'),
              compact: true,
              icon: CupertinoIcons.chat_bubble_2,
              onPressed: _openOfficialNoticeDialogFromSettings,
            ),
            WinButton(
              '检查更新',
              compact: true,
              icon: CupertinoIcons.arrow_down_circle,
              onPressed: _showUpdateCheckSheet,
            ),
          ]),
          Expanded(
            child: LayoutBuilder(
              builder: (_, stageBox) {
                final narrowStage = stageBox.maxWidth < 760;
                final navWidth = narrowStage ? 148.0 : 192.0;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: navWidth,
                      child: WinPanel(
                        radius: 16,
                        padding: const EdgeInsets.all(8),
                        child: LayoutBuilder(
                          builder: (_, navBox) {
                            final gap = navBox.maxHeight < 360 ? 2.0 : 4.0;
                            return ListView(
                              padding: EdgeInsets.zero,
                              children: [
                                for (final (label, tabIcon) in tabs)
                                  Padding(
                                    padding: EdgeInsets.only(bottom: gap),
                                    child: WinButton(
                                      label,
                                      compact: true,
                                      expand: true,
                                      icon: narrowStage ? null : tabIcon,
                                      selected: label == _windowsSettings,
                                      onPressed: () => _updateWindowsState(
                                        () => _windowsSettings = label,
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                    SizedBox(width: narrowStage ? 16 : 26),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.only(bottom: 20),
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 920),
                            child: WindowsSettingsRegion(
                              child: _windowsSettingsContent(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _windowsSettingsContent() {
    if (_windowsSettings == '背景与外观') return const WindowsAppearanceSettings();
    if (_windowsSettings == 'AI 实验室') {
      return WindowsAiLabPanel(
        urlOpener: widget.onOpenExternalUrlForTest,
        onChanged: () {
          if (mounted) _updateWindowsState(() {});
        },
      );
    }
    if (_windowsSettings == '首页与排版') {
      return _buildLayoutSettingsSection(
        context,
        () => _updateWindowsState(() {}),
      );
    }
    if (_windowsSettings == '播放') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WindowsPlaybackEnhancementGroup(
            storage: widget.storage,
            onChanged: () => _updateWindowsState(() {}),
          ),
          const SizedBox(height: 22),
          _buildPlaybackSettingsSection(
            context,
            () => _updateWindowsState(() {}),
          ),
        ],
      );
    }
    if (_windowsSettings == '更多设置') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WinSettingsGroup(
            header: '窗口与系统托盘',
            footer:
                '选择点击右上角关闭按钮时的默认行为。最小化到系统托盘后，可在 Windows 任务栏右下角单击图标恢复窗口或右键退出程序。',
            children: [
              WinSettingsRow(
                key: const ValueKey('windows-close-action-tray'),
                title: '关闭按钮默认隐藏到右下角任务栏',
                subtitle: '点击关闭按钮时快速隐藏到系统托盘并暂停播放，避免后台重新启动等待',
                icon: CupertinoIcons.tray_arrow_down,
                trailing: Icon(
                  widget.storage.windowsCloseAction == 'tray'
                      ? CupertinoIcons.checkmark_circle_fill
                      : CupertinoIcons.circle,
                  size: 20,
                  color: widget.storage.windowsCloseAction == 'tray'
                      ? winAccent(context)
                      : winMuted(context),
                ),
                onTap: () async {
                  await widget.storage.setWindowsCloseAction('tray');
                  if (mounted) _updateWindowsState(() {});
                },
              ),
              WinSettingsRow(
                key: const ValueKey('windows-close-action-exit'),
                title: '点击关闭按钮直接退出应用',
                subtitle: '立即隐藏窗口并在后台快速完成收尾，直接关闭程序不驻留托盘',
                icon: CupertinoIcons.power,
                trailing: Icon(
                  widget.storage.windowsCloseAction != 'tray'
                      ? CupertinoIcons.checkmark_circle_fill
                      : CupertinoIcons.circle,
                  size: 20,
                  color: widget.storage.windowsCloseAction != 'tray'
                      ? winAccent(context)
                      : winMuted(context),
                ),
                onTap: () async {
                  await widget.storage.setWindowsCloseAction('exit');
                  if (mounted) _updateWindowsState(() {});
                },
              ),
            ],
          ),
          const SizedBox(height: 22),
          _buildAppearanceSettingsSection(
            context,
            () => _updateWindowsState(() {}),
          ),
          const SizedBox(height: 22),
          _buildCloudAndDataSettingsSection(
            context,
            () => _updateWindowsState(() {}),
          ),
          const SizedBox(height: 22),
          _WindowsMediaCacheAndRuntimeSection(
            storage: widget.storage,
            onChanged: () => _updateWindowsState(() {}),
          ),
          const SizedBox(height: 22),
          WinSettingsGroup(
            header: '版本与诊断',
            children: [
              WinSettingsRow(
                title: '软件更新与版本',
                value: 'v$_currentAppVersion',
                icon: CupertinoIcons.arrow_down_circle,
                onTap: _showUpdateCheckSheet,
              ),
              WinSettingsRow(
                title: '导出诊断日志包',
                subtitle: '导出脱敏环境信息与最近的运行日志',
                icon: CupertinoIcons.doc_plaintext,
                onTap: () => _exportDiagnosticsBundle(context),
              ),
              if (!OhosRuntime.isOhos)
                WinSettingsRow(
                  title: '重新查看新手引导',
                  subtitle: '回顾配置导入、多端同步与桌面快捷键指南',
                  icon: CupertinoIcons.sparkles,
                  onTap: () => _openOnboardingRoute(isReplay: true),
                ),
            ],
          ),
          const SizedBox(height: 22),
          WinSettingsGroup(
            header: '联系反馈与官方交流',
            footer: OfficialChannelInfo.antiTamperWarning,
            children: [
              Builder(
                builder: (rowCtx) => WinSettingsRow(
                  key: const ValueKey('windows-settings-author-socials'),
                  title: '联系反馈作者（各社媒账号名）',
                  subtitle: OfficialChannelInfo.authorSocialSummary,
                  value: '复制',
                  icon: CupertinoIcons.person_crop_circle_badge_checkmark,
                  onTap: () => _copyAuthorSocialName(originContext: rowCtx),
                ),
              ),
              Builder(
                builder: (rowCtx) => WinSettingsRow(
                  key: const ValueKey('windows-settings-official-community'),
                  title: '官网交流群',
                  subtitle: OfficialChannelInfo.officialCommunityUrl,
                  value: '打开官网',
                  icon: CupertinoIcons.chat_bubble_2_fill,
                  onTap: () => _openOfficialCommunityLink(originContext: rowCtx),
                ),
              ),
              Builder(
                builder: (rowCtx) => WinSettingsRow(
                  key: const ValueKey('windows-settings-donate-support'),
                  title: '捐赠支持作者',
                  subtitle: 'Marco Movie 永久免费开源无广告，欢迎自愿请作者喝杯咖啡',
                  value: '前往捐赠',
                  icon: CupertinoIcons.heart_fill,
                  onTap: () => _openOfficialDonateLink(originContext: rowCtx),
                ),
              ),
              WinSettingsRow(
                key: const ValueKey('windows-settings-official-notice'),
                title: '官方渠道安全声明',
                subtitle:
                    '认准 Marco 官网 ${OfficialChannelInfo.officialWebsiteDisplay}',
                value: '查看',
                icon: CupertinoIcons.shield_lefthalf_fill,
                onTap: _openOfficialNoticeDialogFromSettings,
              ),
            ],
          ),
        ],
      );
    }
    if (_windowsSettings == '内容来源') {
      final enabledSites = _visibleSupportedSites.length;
      final subs = widget.storage
          .getSubscriptions()
          .where((s) => s.isEffectivelyPrivate == _privateSessionUnlocked)
          .toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WinSettingsGroup(
            header: '片源与订阅仓库',
            footer: '支持导入多仓 JSON、CMS 接口与本地/远程订阅源，并可自由排序或禁用单站点。',
            children: [
              WinSettingsRow(
                title: '订阅管理',
                subtitle: '导入、切换、排序与移除订阅',
                value: subs.isEmpty ? '未添加' : '${subs.length} 个订阅',
                icon: CupertinoIcons.doc_on_clipboard,
                onTap: _showSubscriptionManagerSheet,
              ),
              WinSettingsRow(
                title: '片源管理',
                subtitle: '管理各个来源的启用状态与显示顺序',
                value: _activeSite?.name ??
                    (enabledSites > 0 ? '$enabledSites 个可用' : '未选择'),
                icon: CupertinoIcons.layers_alt,
                onTap: _showSitePickerDialog,
              ),
              WinSettingsRow(
                title: '仓库管理',
                subtitle: '切换多仓配置线路',
                icon: CupertinoIcons.archivebox,
                onTap: _showDepotPickerDialog,
              ),
              WinSettingsRow(
                title: '添加来源',
                subtitle: '粘贴订阅地址或导入本地配置文件',
                value: '导入',
                icon: CupertinoIcons.plus_circle,
                onTap: _showImportConfigDialog,
              ),
            ],
          ),
        ],
      );
    }
    if (_windowsSettings == '账号') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WinSettingsGroup(
            header: '网盘账号连接',
            footer: '登录网盘账号后即可直接点播网盘原画片源，所有授权凭证仅保存在当前设备本地。',
            children: [
              for (final drive in NetdiskService.drives)
                Builder(
                  builder: (_) {
                    final connected =
                        widget.storage.isNetdiskLoggedIn(drive.key);
                    return WinSettingsRow(
                      title: drive.providerName,
                      subtitle: connected ? '已连接，支持原画直连播放' : '尚未连接账号',
                      value: connected ? '已连接' : '尚未连接',
                      icon: connected
                          ? CupertinoIcons.checkmark_seal_fill
                          : CupertinoIcons.cloud,
                      onTap: () => showNetdiskAccountSheet(
                        context,
                        widget.storage,
                        initialDriveKey: drive.key,
                        onChanged: () {
                          if (mounted) _updateWindowsState(() {});
                        },
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WinSettingsGroup(
          header: '多端同步与本地备份',
          footer: '支持在局域网或云端同步收藏、观看进度与订阅源，也可随时导出完整离线备份包。',
          children: [
            WinSettingsRow(
              title: '多端网络同步',
              subtitle: '同步收藏、观看进度与内容来源',
              icon: CupertinoIcons.arrow_2_circlepath_circle,
              onTap: _openCloudSyncCenter,
            ),
            WinSettingsRow(
              title: '导出与恢复备份',
              subtitle: '保存或恢复应用配置与媒体库记录',
              icon: CupertinoIcons.arrow_up_doc,
              onTap: _showBackupRestoreDialog,
            ),
          ],
        ),
        const SizedBox(height: 22),
        WinSettingsGroup(
          header: '隐私隔离',
          footer: '隐私空间使用独立口令保护，退出后自动清空内存缓存，不与主片库混排。',
          children: [
            WinSettingsRow(
              title: '隐私空间',
              subtitle: '访问独立的私密收藏和内容来源',
              value: _privateSessionUnlocked ? '已解锁' : '进入',
              icon: CupertinoIcons.lock_shield,
              onTap: _openPrivateSpaceWithAuth,
            ),
          ],
        ),
      ],
    );
  }

  Widget _windowsWelcome() => _windowsEmpty(
        '从一部影片开始。',
        '添加内容来源，搜索想看的影片。你的收藏与观看记录会保存在这里。',
        action: _showImportConfigDialog,
      );

  Widget _windowsSearch(double pad) {
    final entries = <String, CmsSite>{
      for (final site in _visibleSupportedSites)
        '${site.subscriptionId}:${site.key}': site,
      for (final row in _searchResults)
        '${row.$1.subscriptionId}:${row.$1.key}': row.$1,
    };
    final preferredSiteKey = _activeSite == null
        ? null
        : '${_activeSite!.subscriptionId}:${_activeSite!.key}';
    final allGroups = WorkAggregation.aggregateSearchResults(
      results: _searchResults,
      query: _searchController.text,
      sourceLabelOf: (site) => site.name,
      preferredSiteKey: preferredSiteKey,
    );
    final groups = _searchSiteFilterKey.isEmpty
        ? allGroups
        : allGroups
            .map((g) => g.anchoredToSiteKey(_searchSiteFilterKey))
            .whereType<AggregatedWorkGroup>()
            .toList();
    final history =
        widget.storage.getSearchHistory(forPrivate: _privateSessionUnlocked);
    final isGridLayout = widget.storage.windowsSearchLayout != 'list';
    final isDark = winDark(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(pad, 8, pad, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _windowsHeading(
            _privateSessionUnlocked ? '隐私空间搜索' : '搜索',
            actions: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: .06)
                      : const Color(0x0D0F172A),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: winSurfaceBorder(context)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _windowsSearchLayoutToggleButton(
                      key: const ValueKey('win-search-view-grid'),
                      icon: CupertinoIcons.square_grid_2x2,
                      label: '海报',
                      selected: isGridLayout,
                      onTap: () async {
                        if (isGridLayout) return;
                        await widget.storage.setWindowsSearchLayout('grid');
                        if (mounted) _updateWindowsState(() {});
                      },
                    ),
                    const SizedBox(width: 2),
                    _windowsSearchLayoutToggleButton(
                      key: const ValueKey('win-search-view-list'),
                      icon: CupertinoIcons.list_bullet,
                      label: '列表',
                      selected: !isGridLayout,
                      onTap: () async {
                        if (!isGridLayout) return;
                        await widget.storage.setWindowsSearchLayout('list');
                        if (mounted) _updateWindowsState(() {});
                      },
                    ),
                  ],
                ),
              ),
              if (history.isNotEmpty)
                WinButton(
                  '清空历史',
                  compact: true,
                  icon: CupertinoIcons.trash,
                  onPressed: () async {
                    await widget.storage.clearSearchHistory(
                      forPrivate: _privateSessionUnlocked,
                    );
                    if (mounted) _updateWindowsState(() {});
                  },
                ),
            ],
          ),
          WinPanel(
            radius: 16,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.search,
                  size: 18,
                  color: winAccent(context),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    key: const ValueKey('windows-search-input'),
                    controller: _searchController,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    style: TextStyle(
                      color: winInk(context),
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '搜索影片、剧集、演员或导演…',
                      hintStyle: TextStyle(
                        color: winMuted(context),
                        fontSize: 14,
                      ),
                      border: InputBorder.none,
                    ),
                    onChanged: (_) {
                      if (mounted) _updateWindowsState(() {});
                    },
                    onSubmitted: (kw) {
                      if (_searchController.value.isComposingRangeValid) {
                        return;
                      }
                      _runGlobalSearch(kw);
                    },
                  ),
                ),
                if (_searchController.text.isNotEmpty) ...[
                  IconButton(
                    tooltip: '清除输入',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      CupertinoIcons.xmark_circle_fill,
                      size: 16,
                      color: winMuted(context),
                    ),
                    onPressed: () {
                      _searchController.clear();
                      _updateWindowsState(() {});
                    },
                  ),
                  const SizedBox(width: 4),
                ],
                WinButton(
                  '搜索',
                  compact: true,
                  selected: true,
                  onPressed: () => _runGlobalSearch(_searchController.text),
                ),
                if (!_privateSessionUnlocked &&
                    AiLabPasscodeStore.instance.isUnlocked) ...[
                  const SizedBox(width: 8),
                  WinButton(
                    'AI 找片',
                    key: const ValueKey('windows-ai-search-btn'),
                    compact: true,
                    icon: CupertinoIcons.sparkles,
                    onPressed: _openWindowsAiSearchDialog,
                  ),
                ],
              ],
            ),
          ),
          if (!_searchPerformed && history.isNotEmpty) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final word in history)
                    WinButton(
                      word,
                      compact: true,
                      icon: CupertinoIcons.clock,
                      onPressed: () {
                        _searchController.text = word;
                        _runGlobalSearch(word);
                      },
                    ),
                ],
              ),
            ),
          ],
          if (entries.isNotEmpty) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: WinButton(
                      allGroups.isNotEmpty
                          ? '全部片源 (${allGroups.length})'
                          : '全部片源',
                      compact: true,
                      selected: _searchSiteFilterKey.isEmpty,
                      onPressed: () =>
                          _updateWindowsState(() => _searchSiteFilterKey = ''),
                    ),
                  ),
                  for (final entry in entries.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 180),
                        child: Tooltip(
                          message: entry.value.name,
                          child: WinButton(
                            entry.value.name,
                            compact: true,
                            selected: entry.key == _searchSiteFilterKey,
                            onPressed: () => _updateWindowsState(
                              () => _searchSiteFilterKey = entry.key,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (_searching)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  minHeight: 2,
                  color: winAccent(context),
                ),
              ),
            ),
          if (_searchNotices.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 112),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final entry in _searchNotices.entries)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  entry.value,
                                  style: TextStyle(
                                    color: winMuted(context),
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                              if (_searchVerificationSites[entry.key]
                                  case final site?)
                                SourceVerificationButton(
                                  client: widget.client,
                                  site: site,
                                  onVerified: () => _retryVerifiedSearch(site),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 14),
          Expanded(
            child: groups.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _searching
                              ? CupertinoIcons.sparkles
                              : CupertinoIcons.search,
                          size: 32,
                          color: winMuted(context).withValues(alpha: 0.55),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _searching
                              ? '正在并发检索已启用的片源…'
                              : !_searchPerformed
                                  ? '输入片名，开始查找想看的内容。'
                                  : '没有匹配影片，试试其他关键词或片源。',
                          style: TextStyle(
                            color: winMuted(context),
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, box) => isGridLayout
                        ? _windowsSearchPosterGrid(groups, box.maxWidth)
                        : _windowsSearchAdaptiveList(groups, box.maxWidth),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _windowsSearchLayoutToggleButton({
    Key? key,
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final isDark = winDark(context);
    final selectedBg = isDark ? const Color(0xFF283852) : Colors.white;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: key,
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? selectedBg : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            border: selected
                ? Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.14)
                        : const Color(0x140F172A),
                  )
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 13.5,
                color: selected
                    ? (isDark ? Colors.white : winInk(context))
                    : winMuted(context),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  color: selected
                      ? (isDark ? Colors.white : winInk(context))
                      : winMuted(context),
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _windowsSearchPosterGrid(
    List<AggregatedWorkGroup> groups,
    double maxWidth,
  ) {
    final densityScale = switch (widget.storage.gridDensity) {
      'compact' => 0.84,
      'comfortable' => 1.18,
      _ => 1.0,
    };
    final baseTarget = maxWidth >= 1600
        ? 196.0
        : (maxWidth >= 1100 ? 180.0 : 156.0);
    final targetExtent = (baseTarget * densityScale).clamp(132.0, 260.0);
    final gap = maxWidth >= 1100 ? 20.0 : 14.0;
    final columns =
        ((maxWidth + gap) / (targetExtent + gap)).floor().clamp(2, 9);
    final cardWidth = (maxWidth - (columns - 1) * gap) / columns;
    final posterHeight = cardWidth * 1.5;
    const footerHeight = 60.0;

    return KeyedSubtree(
      key: const ValueKey('windows-search-grid-view'),
      child: GridView.builder(
        key: const PageStorageKey('windows-search-results'),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: gap,
          mainAxisSpacing: 20,
          mainAxisExtent: posterHeight + footerHeight,
        ),
        itemCount: groups.length,
        itemBuilder: (context, i) {
          final group = groups[i];
          final primary = group.primarySource;
          final site = primary.site;
          final video = primary.video;
          final meta = [group.year, group.remarks]
              .where((s) => s.trim().isNotEmpty)
              .join(' · ');
          final multiSource = group.sourceCount > 1;
          return WinHoverPosterCard(
            inkKey: ValueKey('windows-search-${group.cardKeySuffix}'),
            aspectRatio: 2 / 3,
            radius: 15,
            title: group.displayTitle,
            subtitle: meta.isNotEmpty ? meta : group.sourceBadgeText,
            onTap: () => _openVideoDetail(
              site,
              video,
              initialSources: group.sources,
            ),
            media: PosterImage(
              url: group.poster,
              title: site.isEffectivelyPrivate ? '' : group.displayTitle,
              year: group.year,
              placeholder: const ColoredBox(
                color: Color(0xFF1A202C),
                child: Center(
                  child: Icon(
                    CupertinoIcons.film,
                    color: Color(0x44FFFFFF),
                    size: 30,
                  ),
                ),
              ),
            ),
            overlay: Positioned(
              top: 8,
              left: 8,
              right: 8,
              child: Align(
                alignment: Alignment.topLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7.5,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: multiSource
                        ? const Color(0xD91E5EFF)
                        : const Color(0xBF0B0F17),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: Colors.white.withValues(
                        alpha: multiSource ? 0.28 : 0.14,
                      ),
                      width: 0.6,
                    ),
                  ),
                  child: Text(
                    group.sourceBadgeText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _windowsSearchAdaptiveList(
    List<AggregatedWorkGroup> groups,
    double maxWidth,
  ) {
    final twoColumns = maxWidth >= 1360;
    final compact = maxWidth < 780;
    final thumbWidth = compact ? 124.0 : (twoColumns ? 168.0 : 186.0);
    final thumbHeight = compact ? 74.0 : (twoColumns ? 96.0 : 106.0);
    final titleSize = compact ? 15.0 : (twoColumns ? 16.0 : 17.5);

    Widget buildRow(AggregatedWorkGroup group) {
      final primary = group.primarySource;
      final site = primary.site;
      final video = primary.video;
      final multiSource = group.sourceCount > 1;
      return WinPanel(
        padding: EdgeInsets.zero,
        radius: 16,
        child: InkWell(
          key: ValueKey('windows-search-${group.cardKeySuffix}'),
          splashFactory: NoSplash.splashFactory,
          onTap: () => _openVideoDetail(
            site,
            video,
            initialSources: group.sources,
          ),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: EdgeInsets.all(compact ? 10 : 13),
            child: Row(
              children: [
                SizedBox(
                  width: thumbWidth,
                  height: thumbHeight,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: LandscapePosterImage(
                      url: group.poster,
                      title:
                          site.isEffectivelyPrivate ? '' : group.displayTitle,
                      year: group.year,
                      allowExternalLookup: !site.isEffectivelyPrivate,
                      placeholder: const ColoredBox(color: Color(0x30273548)),
                    ),
                  ),
                ),
                SizedBox(width: compact ? 14 : 18),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              group.displayTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: winInk(context),
                                fontSize: titleSize,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (multiSource) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: winAccent(context).withValues(
                                  alpha: winDark(context) ? 0.24 : 0.12,
                                ),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: winAccent(context).withValues(
                                    alpha: 0.45,
                                  ),
                                ),
                              ),
                              child: Text(
                                group.sourceBadgeText,
                                style: TextStyle(
                                  color: winAccent(context),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 7),
                      Text(
                        [
                          group.year,
                          group.remarks,
                          if (!multiSource) group.sourceBadgeText,
                          if (multiSource)
                            group.sources
                                .map((s) => s.sourceLabel)
                                .take(3)
                                .join(' / '),
                        ].where((v) => v.isNotEmpty).join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: winMuted(context),
                          fontSize: compact ? 12 : 12.8,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  CupertinoIcons.chevron_right,
                  color: winMuted(context),
                  size: 15,
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (twoColumns) {
      return KeyedSubtree(
        key: const ValueKey('windows-search-list-view'),
        child: GridView.builder(
          key: const PageStorageKey('windows-search-results'),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 16,
            mainAxisSpacing: 14,
            mainAxisExtent: thumbHeight + 28,
          ),
          itemCount: groups.length,
          itemBuilder: (_, i) => buildRow(groups[i]),
        ),
      );
    }
    return KeyedSubtree(
      key: const ValueKey('windows-search-list-view'),
      child: ListView.separated(
        key: const PageStorageKey('windows-search-results'),
        itemCount: groups.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, i) => buildRow(groups[i]),
      ),
    );
  }
}

class _WindowsPlaybackEnhancementGroup extends StatefulWidget {
  final StorageService storage;
  final VoidCallback onChanged;

  const _WindowsPlaybackEnhancementGroup({
    required this.storage,
    required this.onChanged,
  });

  @override
  State<_WindowsPlaybackEnhancementGroup> createState() =>
      _WindowsPlaybackEnhancementGroupState();
}

class _WindowsPlaybackEnhancementGroupState
    extends State<_WindowsPlaybackEnhancementGroup> {
  final WindowsVideoQualityController _qualityController =
      WindowsVideoQualityController();
  late WindowsPlaybackEngine _windowsEngine;
  WindowsQualityPreset _qualityPreset = WindowsQualityPreset.balancedHq;
  AudioLoudnessPreset _loudnessPreset = AudioLoudnessPreset.off;

  @override
  void initState() {
    super.initState();
    _windowsEngine = WindowsPlaybackEngine.fromId(
      widget.storage.windowsPlaybackEngine,
    );
    unawaited(_loadPresets());
  }

  Future<void> _loadPresets() async {
    final quality = await WindowsVideoQualityController.readSavedQualityPreset();
    final loudness =
        await WindowsVideoQualityController.readSavedLoudnessPreset();
    if (!mounted) return;
    setState(() {
      _qualityPreset = quality;
      _loudnessPreset = loudness;
    });
  }

  @override
  void dispose() {
    _qualityController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isMdk = _windowsEngine == WindowsPlaybackEngine.mdk;
    return WinSettingsGroup(
      header: 'Windows 播放引擎、画质与流媒体净化',
      footer: isMdk
          ? '当前已选用 MDK 核显兼容引擎：采用原生 D3D11 / MFT / DXVA 零拷贝硬解，显著降低 Intel / AMD 核显占用并提升 4K/HDR 流畅度；播放页右下角「更多」可随时热切引擎。'
          : '高画质 HDR 映射档与人声均衡增强适用于 MPV 引擎（MDK 引擎不应用此滤镜，核显轻薄本推荐切换为 MDK 核显兼容引擎）；切换后下次起播生效，播放中亦可在右下角实时热切。',
      children: [
        Padding(
          key: const ValueKey('windows-settings-playback-engine'),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(CupertinoIcons.desktopcomputer,
                      size: 20, color: winMuted(context)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Windows 播放引擎',
                          style: TextStyle(
                            color: winInk(context),
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _windowsEngine.descriptionZh,
                          style: TextStyle(
                            color: winMuted(context),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final engine in const <WindowsPlaybackEngine>[
                    WindowsPlaybackEngine.mdk,
                    WindowsPlaybackEngine.mpv,
                  ])
                    WinButton(
                      engine.labelZh,
                      key: ValueKey('win-setting-engine-${engine.id}'),
                      selected: _windowsEngine == engine,
                      onPressed: () async {
                        setState(() => _windowsEngine = engine);
                        await widget.storage.setWindowsPlaybackEngine(
                          engine.id,
                        );
                        widget.onChanged();
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          key: const ValueKey('windows-settings-video-quality'),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(CupertinoIcons.sparkles,
                      size: 20, color: winMuted(context)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Windows 渲染画质预设',
                          style: TextStyle(
                            color: winInk(context),
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _qualityPreset.descriptionZh,
                          style: TextStyle(
                            color: winMuted(context),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in WindowsQualityPreset.values)
                    WinButton(
                      preset == WindowsQualityPreset.balancedHq
                          ? '${preset.labelZh}（推荐）'
                          : preset.labelZh,
                      key: ValueKey('win-setting-quality-${preset.id}'),
                      selected: _qualityPreset == preset,
                      onPressed: () async {
                        setState(() => _qualityPreset = preset);
                        await _qualityController.saveQualityPreset(preset);
                        widget.onChanged();
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          key: const ValueKey('windows-settings-audio-loudness'),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(CupertinoIcons.waveform,
                      size: 20, color: winMuted(context)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '人声均衡与对白清晰增强',
                          style: TextStyle(
                            color: winInk(context),
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _loudnessPreset.descriptionZh,
                          style: TextStyle(
                            color: winMuted(context),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in AudioLoudnessPreset.values)
                    WinButton(
                      preset.labelZh,
                      key: ValueKey('win-setting-loudness-${preset.id}'),
                      selected: _loudnessPreset == preset,
                      onPressed: () async {
                        setState(() => _loudnessPreset = preset);
                        await _qualityController.saveLoudnessPreset(preset);
                        widget.onChanged();
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        WinSettingsRow(
          key: const ValueKey('windows-settings-hls-ad-strip'),
          title: 'HLS 点播切片去广告',
          subtitle: '自动识别点播 M3U8 中插入的异域断层短插播广告并剥离（直播流不触发）',
          icon: CupertinoIcons.shield_lefthalf_fill,
          trailing: CupertinoSwitch(
            value: widget.storage.hlsAdStripEnabled,
            activeTrackColor: AppleColors.systemGreen,
            onChanged: (v) async {
              await widget.storage.setHlsAdStripEnabled(v);
              LocalMediaLease.defaultHlsAdStripEnabled = v;
              widget.onChanged();
            },
          ),
        ),
      ],
    );
  }
}

class _WindowsMediaCacheAndRuntimeSection extends StatefulWidget {
  final StorageService storage;
  final VoidCallback onChanged;

  const _WindowsMediaCacheAndRuntimeSection({
    required this.storage,
    required this.onChanged,
  });

  @override
  State<_WindowsMediaCacheAndRuntimeSection> createState() =>
      _WindowsMediaCacheAndRuntimeSectionState();
}

class _WindowsMediaCacheAndRuntimeSectionState
    extends State<_WindowsMediaCacheAndRuntimeSection> {
  int _cacheBytes = 0;
  bool _clearingCache = false;
  late PythonRuntimeStatus _pythonStatus;
  Map<String, dynamic>? _webview2Status;

  @override
  void initState() {
    super.initState();
    _pythonStatus = PythonSourceHost.desktopRuntimeStatus();
    unawaited(_refreshStatus());
  }

  Future<void> _refreshStatus() async {
    final pyStatus = PythonSourceHost.desktopRuntimeStatus();
    if (mounted) {
      setState(() => _pythonStatus = pyStatus);
    }
    final webviewFuture = DesktopWebViewJsBridge.instance.getStatus().then((wv) {
      if (!mounted) return;
      setState(() => _webview2Status = wv);
    });
    final bytesFuture = DiskBlockCache.instance.currentCacheBytes().then((b) {
      if (!mounted) return;
      setState(() => _cacheBytes = b);
    });
    await Future.wait<void>([webviewFuture, bytesFuture]);
  }

  static String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  static String _cacheOptionLabel(int mb) {
    if (mb <= 0) return '关闭';
    if (mb == StorageService.defaultDiskCacheMaxMb) return '$mb MB（默认）';
    if (mb >= 1024) return '${mb ~/ 1024} GB';
    return '$mb MB';
  }

  @override
  Widget build(BuildContext context) {
    final wv = _webview2Status;
    final wvReady = wv?['available'] == true;
    final wvVersion = (wv?['version'] ?? '').toString();
    final wvReason = (wv?['reason'] ?? 'checking').toString();
    final pySummary = _pythonStatus.ready
        ? '已就绪 · CPython ${_pythonStatus.version}'
        : '未就绪 (${_pythonStatus.reason})';
    final wvSummary = wv == null
        ? '正在检测…'
        : (wvReady
            ? '已就绪${wvVersion.isNotEmpty ? " · v$wvVersion" : ""}'
            : '不可用 ($wvReason)');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WinSettingsGroup(
          header: '媒体磁盘块缓存',
          footer: '点播直链按 256 KiB 对齐分块落盘缓存，加速拖动回放并降低网盘/直链重复拉流。',
          children: [
            Padding(
              key: const ValueKey('windows-settings-disk-cache'),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(CupertinoIcons.archivebox,
                          size: 20, color: winMuted(context)),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '媒体磁盘块缓存上限',
                              style: TextStyle(
                                color: winInk(context),
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '当前已用空间：${_formatBytes(_cacheBytes)}',
                              key: const ValueKey(
                                  'windows-settings-disk-cache-used'),
                              style: TextStyle(
                                color: winMuted(context),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      WinButton(
                        _clearingCache ? '清理中…' : '一键清理缓存',
                        key: const ValueKey('windows-settings-clear-disk-cache'),
                        onPressed: _clearingCache
                            ? null
                            : () async {
                                setState(() => _clearingCache = true);
                                try {
                                  await DiskBlockCache.instance
                                      .clearDiskCache();
                                  await _refreshStatus();
                                } finally {
                                  if (mounted) {
                                    setState(() => _clearingCache = false);
                                  }
                                }
                              },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final mb
                          in StorageService.allowedDiskCacheMbOptions)
                        WinButton(
                          _cacheOptionLabel(mb),
                          key: ValueKey('win-setting-disk-cache-$mb'),
                          selected: widget.storage.diskCacheMaxMb == mb,
                          onPressed: () async {
                            await widget.storage.setDiskCacheMaxMb(mb);
                            await DiskBlockCache.instance.setMaxMegabytes(mb);
                            await _refreshStatus();
                            widget.onChanged();
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        WinSettingsGroup(
          header: '运行环境状态',
          footer: 'Python 3.11 原生引擎用于本地运行社区 .py 片源；Edge WebView2 引擎负责 Stage-3 动态网页嗅探与异步 JS 源兜底。',
          children: [
            WinSettingsRow(
              key: const ValueKey('windows-runtime-python-status'),
              title: 'Python 3.11 原生引擎',
              subtitle: _pythonStatus.executablePath?.isNotEmpty == true
                  ? _pythonStatus.executablePath
                  : '随包免安装隔离运行时 (requests / lxml / pyquery / pycryptodome)',
              value: pySummary,
              icon: CupertinoIcons.chevron_left_slash_chevron_right,
              trailing: Icon(
                _pythonStatus.ready
                    ? CupertinoIcons.checkmark_circle_fill
                    : CupertinoIcons.exclamationmark_circle,
                size: 18,
                color: _pythonStatus.ready
                    ? AppleColors.systemGreen
                    : winMuted(context),
              ),
              onTap: _refreshStatus,
            ),
            WinSettingsRow(
              key: const ValueKey('windows-runtime-webview2-status'),
              title: 'Edge WebView2 动态嗅探引擎',
              subtitle: wvReady && (wv?['userDataDir'] ?? '').toString().isNotEmpty
                  ? (wv!['userDataDir']).toString()
                  : '系统 Evergreen Runtime 离屏嗅探与异步 DOM/JS 兜底',
              value: wvSummary,
              icon: CupertinoIcons.globe,
              trailing: Icon(
                wvReady
                    ? CupertinoIcons.checkmark_circle_fill
                    : CupertinoIcons.exclamationmark_circle,
                size: 18,
                color: wvReady ? AppleColors.systemGreen : winMuted(context),
              ),
              onTap: _refreshStatus,
            ),
          ],
        ),
      ],
    );
  }
}

class _WindowsAppleTvNavItem extends StatefulWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  const _WindowsAppleTvNavItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.compact,
    required this.onTap,
  });

  @override
  State<_WindowsAppleTvNavItem> createState() => _WindowsAppleTvNavItemState();
}

class _WindowsAppleTvNavItemState extends State<_WindowsAppleTvNavItem> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = winDark(context);
    final accent = winAccent(context);
    final bg = widget.selected
        ? (isDark
            ? Colors.white.withValues(alpha: 0.115)
            : const Color(0xFF162030).withValues(alpha: 0.085))
        : (_hovered
            ? (isDark
                ? Colors.white.withValues(alpha: 0.06)
                : const Color(0x090F172A))
            : Colors.transparent);
    final border = widget.selected
        ? Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.14)
                : const Color(0x160F172A),
          )
        : null;
    final iconColor = widget.selected
        ? accent
        : (_hovered ? winInk(context) : winMuted(context));
    final labelColor = widget.selected
        ? (isDark ? Colors.white : winInk(context))
        : (_hovered ? winInk(context) : winMuted(context));

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: Listener(
        onPointerDown: (_) => setState(() => _pressed = true),
        onPointerUp: (_) => setState(() => _pressed = false),
        onPointerCancel: (_) => setState(() => _pressed = false),
        child: AnimatedScale(
          scale: _pressed ? 0.978 : 1.0,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOutCubic,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              splashFactory: NoSplash.splashFactory,
              highlightColor: Colors.transparent,
              hoverColor: Colors.transparent,
              borderRadius: BorderRadius.circular(11),
              onTap: widget.onTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOutCubic,
                padding: widget.compact
                    ? const EdgeInsets.symmetric(horizontal: 4, vertical: 6)
                    : const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(11),
                  border: border,
                ),
                child: widget.compact
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(widget.icon, size: 18, color: iconColor),
                          const SizedBox(height: 3),
                          Text(
                            widget.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: labelColor,
                              fontSize: 10.5,
                              height: 1.1,
                              fontWeight: widget.selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            width: 3,
                            height: widget.selected ? 16 : 0,
                            margin: EdgeInsets.only(
                              right: widget.selected ? 9 : 0,
                            ),
                            decoration: BoxDecoration(
                              color: accent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          Icon(widget.icon, size: 17, color: iconColor),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              widget.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: labelColor,
                                fontSize: 13.5,
                                letterSpacing: -0.1,
                                fontWeight: widget.selected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WindowsLiveChannelRow extends StatefulWidget {
  final LiveChannel channel;
  final bool selected;
  final String? speedBadge;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onSelectRoute;

  const _WindowsLiveChannelRow({
    required this.channel,
    required this.selected,
    required this.speedBadge,
    required this.onTap,
    this.onSelectRoute,
  });

  @override
  State<_WindowsLiveChannelRow> createState() => _WindowsLiveChannelRowState();
}

class _WindowsLiveChannelRowState extends State<_WindowsLiveChannelRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = winDark(context);
    final accent = winAccent(context);
    final ch = widget.channel;
    final healthColor = LiveHealthVisual.dotColor(ch.health);

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            hoverColor: Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            onTap: widget.onTap,
            onSecondaryTapDown: widget.onSelectRoute == null
                ? null
                : (details) => widget.onSelectRoute!(details.globalPosition),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7.5),
              decoration: BoxDecoration(
                color: widget.selected
                    ? accent.withValues(alpha: isDark ? 0.20 : 0.12)
                    : (_hovered
                        ? (isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : const Color(0x090F172A))
                        : Colors.transparent),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: widget.selected
                      ? accent.withValues(alpha: 0.45)
                      : (_hovered
                          ? winSurfaceBorder(context)
                          : Colors.transparent),
                ),
              ),
              child: Row(
                children: [
                  LiveStationBadge(channel: ch, size: 36, radius: 9.5),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                ch.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: widget.selected && isDark
                                      ? Colors.white
                                      : winInk(context),
                                  fontSize: 13.2,
                                  fontWeight: widget.selected
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                            if (widget.selected) ...[
                              const SizedBox(width: 6),
                              Icon(
                                CupertinoIcons.waveform_path_ecg,
                                size: 13,
                                color: accent,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2.5),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                '${ch.group} · ${ch.urls.length} 线',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: winMuted(context),
                                  fontSize: 11.2,
                                ),
                              ),
                            ),
                            if (widget.speedBadge != null &&
                                widget.speedBadge!.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5.5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: healthColor.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(4.5),
                                ),
                                child: Text(
                                  widget.speedBadge!,
                                  style: TextStyle(
                                    color: healthColor,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (widget.onSelectRoute != null)
                    Builder(
                      builder: (btnCtx) => IconButton(
                        tooltip: '选择线路',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          CupertinoIcons.ellipsis_circle,
                          size: 16,
                          color: _hovered || widget.selected
                              ? winInk(context)
                              : winMuted(context),
                        ),
                        onPressed: () {
                          final box = btnCtx.findRenderObject() as RenderBox?;
                          final pos = box != null
                              ? box.localToGlobal(
                                  box.size.bottomRight(Offset.zero),
                                )
                              : const Offset(240, 240);
                          widget.onSelectRoute!(pos);
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

