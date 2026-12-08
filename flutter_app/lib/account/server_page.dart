import 'package:flutter/material.dart';
import 'api_gateway.dart';
import 'ui.dart';

class AccountServerPage extends StatefulWidget {
  const AccountServerPage({super.key, required this.gateway});
  final ApiAccountGateway gateway;
  @override
  State<AccountServerPage> createState() => _AccountServerPageState();
}

class _AccountServerPageState extends State<AccountServerPage> {
  late final _url = TextEditingController(text: widget.gateway.serverUrl);
  final _form = GlobalKey<FormState>();
  bool _busy = false;
  String? _message;
  bool _ok = false;
  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _message = null;
      _ok = false;
    });
    try {
      await widget.gateway.setServerUrl(_url.text);
      await widget.gateway.checkConnection();
      if (mounted) {
        setState(() {
          _ok = true;
          _message =
              'Đã kết nối máy chủ và PostgreSQL. Bạn có thể đăng ký hoặc đăng nhập.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _message = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PortalPage(
    title: 'Máy chủ tài khoản',
    subtitle: 'Kết nối để đăng nhập, giữ lịch sử và đồng bộ thiết lập.',
    child: surface(
      Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Địa chỉ máy chủ',
              style: TextStyle(color: cream, fontSize: 20),
            ),
            const SizedBox(height: 16),
            TextFormField(
              key: const ValueKey('account-server-url'),
              controller: _url,
              enabled: !_busy && widget.gateway.player == null,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Địa chỉ',
                hintText: 'http://192.168.1.10:8000',
              ),
              validator: (value) {
                try {
                  ApiAccountGateway.normalizeUrl(value ?? '');
                  return null;
                } catch (e) {
                  return e.toString();
                }
              },
              onFieldSubmitted: (_) => _check(),
            ),
            const SizedBox(height: 16),
            const Text(
              'Điện thoại thật: dùng địa chỉ IP Wi-Fi của laptop, ví dụ http://192.168.1.10:8000. Hai máy cần cùng Wi-Fi và dịch vụ tài khoản phải đang chạy.\n\nGiả lập Android: http://10.0.2.2:8000. Trình duyệt trên laptop: http://127.0.0.1:8000. Máy chủ trên Internet: dùng HTTPS.',
              style: TextStyle(color: muted, height: 1.6),
            ),
            if (_message != null) ...[
              const SizedBox(height: 18),
              note(_message!, color: _ok ? teal : gold),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              key: const ValueKey('account-server-check'),
              onPressed: _busy || widget.gateway.player != null ? null : _check,
              icon: const Icon(Icons.wifi_find),
              label: Text(_busy ? 'ĐANG KIỂM TRA…' : 'LƯU VÀ KIỂM TRA KẾT NỐI'),
            ),
            if (_ok)
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Về đăng nhập'),
              ),
          ],
        ),
      ),
    ),
  );
}
