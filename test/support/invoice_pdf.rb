module InvoicePdf
  module_function

  def build(lines)
    content = +"BT /F1 12 Tf 72 720 Td "
    Array(lines).each_with_index do |line, index|
      content << "0 -18 Td " if index.positive?
      content << "(#{line.to_s.gsub(/[()\\]/, "\\\\\\0")}) Tj "
    end
    content << "ET"

    objects = [
      "1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj",
      "2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj",
      "3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >> endobj",
      "4 0 obj << /Length #{content.bytesize} >> stream\n#{content}\nendstream endobj",
      "5 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj"
    ]
    body = +"%PDF-1.4\n"
    offsets = objects.map do |object|
      offset = body.bytesize
      body << object << "\n"
      offset
    end
    xref = body.bytesize
    body << "xref\n0 #{objects.size + 1}\n"
    body << "0000000000 65535 f \n"
    offsets.each { |offset| body << format("%010d 00000 n \n", offset) }
    body << "trailer << /Size #{objects.size + 1} /Root 1 0 R >>\nstartxref\n#{xref}\n%%EOF\n"
    body
  end
end
