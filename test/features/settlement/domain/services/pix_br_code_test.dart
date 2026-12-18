import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/features/settlement/domain/services/pix_br_code.dart';

/// Lê o payload EMV (ID + tamanho em 2 dígitos + valor) num mapa.
Map<String, String> _parse(String payload) {
  final out = <String, String>{};
  var i = 0;
  while (i < payload.length) {
    final id = payload.substring(i, i + 2);
    final len = int.parse(payload.substring(i + 2, i + 4));
    out[id] = payload.substring(i + 4, i + 4 + len);
    i += 4 + len;
  }
  return out;
}

void main() {
  group('CRC16', () {
    test('bate com o exemplo do Manual de Padrões do Pix (BCB)', () {
      // Exemplo oficial de QR estático do manual do Banco Central
      const body =
          '00020126580014br.gov.bcb.pix0136123e4567-e12b-12d1-a456-426655440000'
          '5204000053039865802BR5913Fulano de Tal6008BRASILIA62070503***6304';
      expect(PixBrCode.crc16(body), '1D3D');
      expect(PixBrCode.hasValidCrc('${body}1D3D'), isTrue);
    });

    test('CRC16-CCITT-FALSE do vetor padrão "123456789" é 29B1', () {
      expect(PixBrCode.crc16('123456789'), '29B1');
    });

    test('sempre 4 dígitos hex maiúsculos', () {
      for (final s in ['', 'a', 'pix', '0002010102']) {
        expect(PixBrCode.crc16(s), matches(RegExp(r'^[0-9A-F]{4}$')));
      }
    });

    test('CRC alterado ou payload adulterado não passa', () {
      final payload = PixBrCode.build(
        pixKey: 'bia@exemplo.com',
        amountCents: 12345,
        merchantName: 'Bia',
      );
      expect(PixBrCode.hasValidCrc(payload), isTrue);
      final tampered = payload.replaceFirst('123.45', '923.45');
      expect(PixBrCode.hasValidCrc(tampered), isFalse);
    });
  });

  group('payload', () {
    test('reproduz o exemplo do manual quando os campos são os mesmos', () {
      final payload = PixBrCode.build(
        pixKey: '123e4567-e12b-12d1-a456-426655440000',
        merchantName: 'Fulano de Tal',
        merchantCity: 'BRASILIA',
      );
      expect(
        payload,
        '00020126580014br.gov.bcb.pix0136123e4567-e12b-12d1-a456-426655440000'
        '5204000053039865802BR5913Fulano de Tal6008BRASILIA62070503***63041D3D',
      );
    });

    test('leva chave, valor, moeda e país nos campos certos', () {
      final payload = PixBrCode.build(
        pixKey: 'Bia@Exemplo.com ',
        amountCents: 15075,
        merchantName: 'Bia',
      );
      final f = _parse(payload);
      expect(f['00'], '01');
      expect(_parse(f['26']!), {'00': 'br.gov.bcb.pix', '01': 'bia@exemplo.com'});
      expect(f['52'], '0000');
      expect(f['53'], '986');
      expect(f['54'], '150.75');
      expect(f['58'], 'BR');
      expect(f['59'], 'Bia');
      expect(f['60'], 'BRASIL');
      expect(_parse(f['62']!), {'05': '***'});
      expect(payload.substring(payload.length - 8, payload.length - 4), '6304');
      expect(PixBrCode.hasValidCrc(payload), isTrue);
    });

    test('sem valor (ou zero) não manda o campo 54', () {
      final f = _parse(PixBrCode.build(pixKey: 'a@b.com', amountCents: 0, merchantName: 'A'));
      expect(f.containsKey('54'), isFalse);
    });

    test('formata centavos com duas casas', () {
      expect(PixBrCode.formatAmount(5), '0.05');
      expect(PixBrCode.formatAmount(100), '1.00');
      expect(PixBrCode.formatAmount(123456), '1234.56');
    });

    test('nome sem acento e cortado em 25 caracteres', () {
      final f = _parse(PixBrCode.build(
        pixKey: 'a@b.com',
        amountCents: 100,
        merchantName: 'Conceição Gonçalves de Araújo Júnior',
      ));
      expect(f['59'], 'Conceicao Goncalves de Ar');
      expect(f['59']!.length, 25);
    });

    test('nome vazio cai num padrão válido', () {
      final f = _parse(PixBrCode.build(pixKey: 'a@b.com', merchantName: '  '));
      expect(f['59'], 'OMNI LAR');
    });

    test('chave vazia ou valor negativo são recusados', () {
      expect(() => PixBrCode.build(pixKey: ' ', merchantName: 'A'), throwsArgumentError);
      expect(
        () => PixBrCode.build(pixKey: 'a@b.com', amountCents: -1, merchantName: 'A'),
        throwsArgumentError,
      );
    });
  });

  group('normalizeKey', () {
    test('e-mail e chave aleatória em minúsculas', () {
      expect(PixBrCode.normalizeKey(' Ana@Mail.COM '), 'ana@mail.com');
      expect(
        PixBrCode.normalizeKey('123E4567-E12B-12D1-A456-426655440000'),
        '123e4567-e12b-12d1-a456-426655440000',
      );
    });

    test('CPF e CNPJ só com dígitos', () {
      expect(PixBrCode.normalizeKey('529.982.247-25'), '52998224725');
      expect(PixBrCode.normalizeKey('52998224725'), '52998224725');
      expect(PixBrCode.normalizeKey('11.222.333/0001-81'), '11222333000181');
    });

    test('telefone vira +55DDDNÚMERO', () {
      expect(PixBrCode.normalizeKey('(11) 98765-4321'), '+5511987654321');
      expect(PixBrCode.normalizeKey('11987654321'), '+5511987654321');
      expect(PixBrCode.normalizeKey('+55 11 98765-4321'), '+5511987654321');
      expect(PixBrCode.normalizeKey('5511987654321'), '+5511987654321');
    });
  });
}
