import 'package:flutter/material.dart';
import 'progress.dart';

class ExpeditionPage extends StatefulWidget {
  const ExpeditionPage({super.key, required this.progress});
  final ExpeditionProgress progress;
  @override
  State<ExpeditionPage> createState() => _ExpeditionPageState();
}

class _ExpeditionPageState extends State<ExpeditionPage> {
  ExpeditionProgress get p => widget.progress;
  Future<void> change(VoidCallback edit) async {
    setState(edit);
    await p.save();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Hành trình · Bộ sưu tập')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'MỖI CHUYẾN ĐI ĐỂ LẠI MỘT DẤU ẤN',
              style: TextStyle(color: Color(0xffdeb779), letterSpacing: 1.5),
            ),
            const SizedBox(height: 12),
            const Text(
              'Một thị trấn, ba nhiệm vụ. Tín hiệu: thu hồi linh kiện rồi đứng yên sửa bộ đàm 3 giây. Hồ sơ: thu hồi theo thứ tự 1→2→3. Tiếp tế: mang hàng làm đi chậm hơn và gây tiếng động lớn hơn. Mỗi lượt đổi vị trí vật phẩm và điểm thoát; thời hạn 3 phút.',
            ),
            const SizedBox(height: 12),
            const Text(
              'CÂN NHẮC ĐƯỜNG ĐI: Đi thẳng đến vật phẩm để tiết kiệm thời gian hoặc vòng qua phòng trú lấy thuốc. Kho vũ khí có súng mạnh nhưng mở hòm lần đầu sẽ kéo quái gần đó tới điều tra. Đóng cửa để cắt đường truy đuổi; cửa vẫn có thể bị phá. Bấm Nghỉ tay để tạm dừng hoàn toàn và thư giãn.',
            ),
            SwitchListTile(
              key: const ValueKey('expedition-enabled'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Chơi Hành trình trong lượt tiếp theo'),
              subtitle: const Text(
                'Tắt để trở lại Sinh tồn 3 phút thông thường. Bài thực hành giữ nguyên.',
              ),
              value: p.enabled,
              onChanged: (v) => change(() => p.enabled = v),
            ),
            const Divider(),
            const Text(
              'CÁCH CHƠI',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Ngồi thoải mái'),
                  selected: p.posture == 'seated',
                  onSelected: (_) => change(() => p.posture = 'seated'),
                ),
                ChoiceChip(
                  label: const Text('Đứng vận động'),
                  selected: p.posture == 'active',
                  onSelected: (_) => change(() {
                    p.posture = 'active';
                    p.assist = true;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              p.posture == 'active'
                  ? 'Camera chỉ cần thấy từ hông/ngực trở lên (đầu, 2 vai, 2 tay). Ngồi hoặc đứng thẳng để hiệu chỉnh. Dịch thân sang trái/phải để đi; nghiêng tới/lui để tiến/lùi; thụt người để ngồi nấp; cổ tay phải điều khiển hướng ngắm. Chắp hai cổ tay trước ngực để bắt đầu/tiếp tục. Nút cảm ứng vẫn dùng được.'
                  : 'Giữ tay thấp ở vị trí camera nhìn rõ. Chỉ cần dịch nhẹ quanh tâm. Có thể chơi một tay hoặc hai tay; hạ tay khỏi khung để tạm nghỉ, rồi xác nhận tiếp tục.',
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Hỗ trợ ngắm và bắn · Hai tay'),
              subtitle: const Text(
                'Chỉ áp dụng chế độ Hai tay. Cơ thể + tay: tay phải ngắm, chụm cái–trỏ tay trái để bắn; thả ra để ngừng.',
              ),
              value: p.assist,
              onChanged: p.posture == 'active'
                  ? null
                  : (v) => change(() => p.assist = v),
            ),
            if (p.posture == 'seated') ...[
              Text('Độ nhạy chuyển động nhỏ: ${p.comfort.toStringAsFixed(1)}×'),
              Slider(
                value: p.comfort,
                min: 1,
                max: 2,
                divisions: 10,
                onChanged: (v) => change(() => p.comfort = v),
              ),
            ],
            const Divider(),
            Text(p.nextGoal, style: const TextStyle(color: Color(0xffdeb779))),
            const SizedBox(height: 12),
            Text(
              'HUY HIỆU · ${expeditionBadges.where(p.earned).length}/${expeditionBadges.length}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            for (final b in expeditionBadges)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  p.earned(b) ? Icons.workspace_premium : Icons.lock_outline,
                  color: p.earned(b) ? const Color(0xffdeb779) : Colors.grey,
                ),
                title: Text(b.name),
                subtitle: Text(b.description),
                trailing: Text('${p.value(b.id).clamp(0, b.goal)}/${b.goal}'),
              ),
            const Divider(),
            const Text(
              'NGOẠI HÌNH · KHÔNG THAY ĐỔI SỨC MẠNH',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Biến thể màu nhân vật, bọc màu súng và vệt đạn. Thành tích mở khóa cho cả hai cách chơi; không cần mua vật phẩm.',
            ),
            for (final entry in expeditionLooks.entries)
              Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      leading: CircleAvatar(
                        backgroundColor: entry.value.$2,
                        child: Icon(
                          p.lookAvailable(entry.key) ? Icons.check : Icons.lock,
                          color: Colors.black,
                        ),
                      ),
                      title: Text(entry.value.$1),
                      subtitle: Text(
                        entry.value.$3 == null
                            ? 'Có sẵn'
                            : 'Mở bằng huy hiệu: ${expeditionBadges.firstWhere((b) => b.id == entry.value.$3).name}',
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(
                        left: 14,
                        right: 14,
                        bottom: 8,
                      ),
                      child: Wrap(
                        spacing: 4,
                        children: [
                          TextButton(
                            onPressed: !p.lookAvailable(entry.key)
                                ? null
                                : () => change(() => p.outfit = entry.key),
                            child: Text(
                              p.outfit == entry.key ? 'Đang mặc' : 'Mặc',
                            ),
                          ),
                          TextButton(
                            onPressed: !p.lookAvailable(entry.key)
                                ? null
                                : () => change(() => p.weaponSkin = entry.key),
                            child: Text(
                              p.weaponSkin == entry.key
                                  ? 'Đang dùng'
                                  : 'Màu súng',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            const Text(
              'KỶ LỤC NHIỆM VỤ',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            if (p.runs.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Chưa có chuyến đi. Bật Hành trình rồi bắt đầu sinh tồn.',
                ),
              ),
            for (final entry in p.bestByMission().entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  entry.key
                      .replaceAll('signal', 'Tín hiệu')
                      .replaceAll('documents', 'Hồ sơ')
                      .replaceAll('supplies', 'Tiếp tế')
                      .replaceAll('.normal', ' · Thường')
                      .replaceAll('.easy', ' · Dễ')
                      .replaceAll('.seated', ' · Ngồi')
                      .replaceAll('.active', ' · Vận động'),
                ),
                trailing: Text('${entry.value} điểm'),
              ),
            const Text(
              'Kết quả Hành trình theo tài khoản được đồng bộ qua lịch sử khi API có kết nối. Ngoại hình đang chọn và cách chơi được lưu trên thiết bị.',
            ),
            if (p.saveFailed || p.unreadable)
              const Text(
                'Chưa lưu được bộ sưu tập trên thiết bị. Dữ liệu cũ được giữ nguyên; hãy thử lại.',
                style: TextStyle(color: Colors.orange),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('VỀ TRANG CHÍNH'),
            ),
          ],
        ),
      ),
    ),
  );
}
