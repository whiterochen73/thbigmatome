# rails の代役。受けた要求を JSON で返すだけで、何もログに出さない
require "socket"
require "json"

server = TCPServer.new("0.0.0.0", 80)
loop do
  Thread.new(server.accept) do |sock|
    line = sock.gets.to_s
    headers = {}
    while (h = sock.gets) && h != "\r\n"
      k, v = h.split(":", 2)
      headers[k.downcase] = v.to_s.strip
    end
    sock.read(headers["content-length"].to_i)
    method, path, = line.split(" ")
    body = JSON.generate(stub: "rails", method: method, path: path, headers: headers)
    sock.write "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}"
  rescue StandardError
    nil
  ensure
    sock.close
  end
end
