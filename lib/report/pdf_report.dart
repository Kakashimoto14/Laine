/// Offline, on-device PDF of the one-page doctor report (package:pdf, pure Dart, no network).
library;

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../engine/dates.dart';
import '../engine/report.dart';

/// The built-in PDF fonts cover Latin-1 only, so typographic characters are mapped to safe ones.
String pdfSafe(String s) {
  const map = {
    '–': '-', '—': '-', '−': '-', '‘': "'", '’': "'", '“': '"', //
    '”': '"', '…': '...', '≥': '>=', '≤': '<=', '•': '-', ' ': ' ', //
    '₱': 'PHP ', '→': '->', '›': '>',
  };
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    if (map.containsKey(ch)) {
      b.write(map[ch]);
    } else if (r <= 0xFF) {
      b.write(ch);
    } else {
      b.write('?');
    }
  }
  return b.toString();
}

const PdfColor _rose = PdfColor.fromInt(0xFF9E334B);
const PdfColor _ink = PdfColor.fromInt(0xFF261D22);
const PdfColor _mute = PdfColor.fromInt(0xFF6E5E66);
const PdfColor _line = PdfColor.fromInt(0xFFEFE6E4);

/// Builds the report as PDF bytes. Runs entirely on the phone.
Future<Uint8List> buildReportPdf(DoctorReport r) async {
  final doc = pw.Document(
    title: 'Laine cycle summary',
    author: 'Laine',
    creator: 'Laine (offline)',
    subject: 'Self-tracked cycle summary for a doctor visit',
  );
  final base = pw.Font.helvetica();
  final bold = pw.Font.helveticaBold();
  pw.TextStyle st(double size, {bool b = false, PdfColor color = _ink}) =>
      pw.TextStyle(font: b ? bold : base, fontSize: size, color: color);

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      maxPages: 2,
      margin: const pw.EdgeInsets.fromLTRB(48, 44, 48, 44),
      footer: (ctx) => pw.Text(
        pdfSafe('Created privately on your phone with Laine. Laine is not a method of birth control and does not diagnose.'),
        style: st(8.5, color: _mute),
      ),
      build: (ctx) => [
        pw.Text('ONE PAGE FOR YOUR OB-GYN', style: st(9, b: true, color: _rose)),
        pw.SizedBox(height: 4),
        pw.Text('Cycle summary', style: st(22, b: true)),
        pw.SizedBox(height: 2),
        pw.Text(pdfSafe('Prepared ${fmtDay(r.prepared)} on this phone. ${DoctorReport.noteLine}'), style: st(10, color: _mute)),
        pw.SizedBox(height: 14),
        pw.Table(
          columnWidths: const {0: pw.FlexColumnWidth(4), 1: pw.FlexColumnWidth(7)},
          border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: _line, width: 0.8)),
          children: [
            for (final (k, v) in r.rows)
              pw.TableRow(children: [
                pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 6), child: pw.Text(pdfSafe(k), style: st(10.5, b: true))),
                pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 6), child: pw.Text(pdfSafe(v), style: st(10.5))),
              ]),
          ],
        ),
        pw.SizedBox(height: 16),
        pw.Text('Things to ask about', style: st(13, b: true)),
        pw.SizedBox(height: 6),
        if (r.asks.isEmpty)
          pw.Text('Nothing flagged', style: st(10.5))
        else
          for (final a in r.asks)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 4),
              child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text('-  ', style: st(10.5)),
                pw.Expanded(child: pw.Text(pdfSafe(a), style: st(10.5))),
              ]),
            ),
        pw.SizedBox(height: 18),
        pw.Text('Notes from my visit', style: st(11, b: true)),
        pw.SizedBox(height: 6),
        for (var i = 0; i < 4; i++)
          pw.Container(
            height: 20,
            decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.8))),
          ),
      ],
    ),
  );
  return doc.save();
}
