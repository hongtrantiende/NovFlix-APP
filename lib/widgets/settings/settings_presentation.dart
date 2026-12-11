import 'package:flutter/widgets.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

import 'classic_settings_icons.dart';

/// Opts the mobile settings index and its immediate categories into the flat
/// presentation. Shared rows elsewhere and the Windows panes keep their style.
class SettingsPresentation extends InheritedWidget {
  const SettingsPresentation({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsPresentation>() !=
      null;

  @override
  bool updateShouldNotify(SettingsPresentation oldWidget) => false;
}

IconData settingsPresentationIcon(String title, IconData fallback) =>
    switch (title) {
      'Cài đặt giao diện' || 'Phong cách chủ đề' || '外观设置' || '主题风格' => LucideIcons.palette,
      'Cài đặt đọc' || '阅读设置' => LucideIcons.book_open,
      'Cài đặt nghe sách' || '听书设置' => LucideIcons.headphones,
      'Cài đặt phim ngắn' || '短剧设置' => LucideIcons.film,
      'Cài đặt mạng' || 'Dịch vụ API' || '网络设置' || '接口服务' => LucideIcons.wifi,
      'Cài đặt tính năng' || '功能设置' => LucideIcons.sliders_horizontal,
      'Quản lý dữ liệu' || '数据管理' => LucideIcons.folder,
      'Cài đặt đồng bộ' || 'Đồng bộ đa thiết bị' || '同步设置' || '多端同步' => LucideIcons.refresh_cw,
      'Nhân lõi' || 'Nhân lõi hiện tại' || '核心库' || '当前核心' => LucideIcons.layers,
      'Nhập nhân lõi' || 'Đang kiểm tra…' || '导入核心库' || '正在校验…' => LucideIcons.folder_plus,
      'Khôi phục nhân lõi tích hợp' || '恢复内置核心' => LucideIcons.rotate_ccw,
      'Hiệu ứng chuyển chủ đề' || '主题切换动画' => LucideIcons.droplet,
      'Chế độ máy tính bảng' || '平板模式' => LucideIcons.tablet,
      'Giọng mặc định' || '默认音色' => LucideIcons.headphones,
      'Tốc độ mặc định' || '默认倍速' => LucideIcons.gauge,
      'Phản hồi rung' || '振动反馈' => LucideIcons.vibrate,
      'Cài đặt proxy' || '代理设置' => LucideIcons.arrow_right_left,
      'Phím tắt phát toàn cục' || '全局播放快捷键' => LucideIcons.play,
      _ => classicSettingsIcon(title, fallback),
    };
