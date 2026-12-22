/// The strip at the bottom of Reports: a small banner labelled "Ad", on its own away from
/// anything to tap. Takes no space at all until an ad has loaded, or when none comes.
library;

import 'package:flutter/material.dart';

import '../services/ads.dart';
import '../theme/app_theme.dart';

class ReportsAd extends StatefulWidget {
  const ReportsAd({super.key});

  @override
  State<ReportsAd> createState() => _ReportsAdState();
}

class _ReportsAdState extends State<ReportsAd> {
  LoadedBanner? _banner;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final b = await Ads.instance.banner();
    if (b == null) return;
    if (!mounted) return b.dispose();
    setState(() => _banner = b);
  }

  @override
  void dispose() {
    _banner?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = _banner;
    if (b == null) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('reports-ad'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: const BoxDecoration(
        color: AppColors.background,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Ad', style: AppText.label),
          const SizedBox(height: 6),
          SizedBox(width: b.size.width, height: b.size.height, child: b.child),
        ],
      ),
    );
  }
}
