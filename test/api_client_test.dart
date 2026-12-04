import 'package:flutter_test/flutter_test.dart';
import 'package:quote/api/api_client.dart';

void main() {
  group('ApiException', () {
    test('携带错误码、消息与字段列表', () {
      const exception = ApiException(
        code: 'VALIDATION_FAILED',
        message: '配置校验失败',
        fields: ['server.port'],
      );

      expect(exception.code, 'VALIDATION_FAILED');
      expect(exception.message, '配置校验失败');
      expect(exception.fields, ['server.port']);
      expect(exception.toString(), contains('VALIDATION_FAILED'));
    });

    test('字段列表默认为空', () {
      const exception = ApiException(code: 'INTERNAL_ERROR', message: '内部错误');
      expect(exception.fields, isEmpty);
    });
  });
}
