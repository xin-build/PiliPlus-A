import 'dart:math';

import 'package:PiliPlus/models/common/search/article_search_type.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/pages/article/view.dart';
import 'package:PiliPlus/pages/search_panel/controller.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class SearchArticleController
    extends SearchPanelController<SearchArticleData, SearchArticleItemModel> {
  SearchArticleController({
    required super.keyword,
    required super.searchType,
    required super.tag,
  });

  @override
  void onInit() {
    super.onInit();
    articleZoneType = ArticleZoneType.all.obs;
    jump2Article();
  }

  void jump2Article() {
    String? cvid = RegExp(
      r'^cv(id)?(\d+)$',
      caseSensitive: false,
    ).matchAsPrefix(keyword)?.group(2);
    if (cvid != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => ArticlePage.toArticlePage(id: cvid, type: .read),
      );
    }
  }

  Rx<ArticleOrderType> articleOrderType = ArticleOrderType.totalrank.obs;

  void onShowFilterDialog(BuildContext context) {
    showDesignBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      title: const Text('专栏筛选'),
      constraints: BoxConstraints(
        maxWidth: min(640, MediaQuery.shortestSideOf(context)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (context, setState) {
          final theme = Theme.of(context);
          return SingleChildScrollView(
            padding: EdgeInsets.only(
              top: 12,
              left: 16,
              right: 16,
              bottom: 32 + MediaQuery.viewPaddingOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      '排序',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: .w700,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () {
                        articleOrderType.value = ArticleOrderType.totalrank;
                        articleZoneType!.value = ArticleZoneType.all;
                        order = '';
                        setState(() {});
                        onSortSearch(getBack: false, label: '已重置筛选');
                      },
                      child: const Text('重置'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(sheetCtx).maybePop(),
                      child: const Text('完成'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ArticleOrderType.values.map(
                    (e) {
                      final isCurr = e == articleOrderType.value;
                      return DesignChoiceChip(
                        selected: isCurr,
                        label: Text(e.label),
                        onSelected: (_) {
                          articleOrderType.value = e;
                          order = e.order;
                          setState(() {});
                          onSortSearch(getBack: false, label: e.label);
                        },
                      );
                    },
                  ).toList(),
                ),
                const SizedBox(height: 20),
                Text(
                  '分区',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: .w700),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ArticleZoneType.values.map(
                    (e) {
                      final isCurr = e == articleZoneType!.value;
                      return DesignChoiceChip(
                        selected: isCurr,
                        label: Text(e.label),
                        onSelected: (_) {
                          articleZoneType!.value = e;
                          setState(() {});
                          onSortSearch(getBack: false, label: e.label);
                        },
                      );
                    },
                  ).toList(),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
