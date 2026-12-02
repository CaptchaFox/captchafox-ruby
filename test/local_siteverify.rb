# frozen_string_literal: true

require "openssl"
require "socket"
require "uri"

# A siteverify on the loopback interface that records every request it receives.
class LocalSiteverify
  Received = Data.define(:method, :path, :content_type, :form)

  def self.answering(status, body)
    new(:answer, status, body)
  end

  # Sends the answer as it is, status line and headers included, then closes the connection.
  def self.raw(answer)
    new(:raw, 0, answer)
  end

  # Receives requests and never answers them while it runs.
  def self.silent
    new(:silent)
  end

  # Sends the status, the headers and the start of a body, then nothing more while it runs.
  def self.stalling(status, start)
    new(:stall, status, start)
  end

  # Sends the status, the headers and the start of a body, then a space every 100 ms until the client goes.
  def self.trickling(status, start)
    new(:trickle, status, start)
  end

  # Sends the status line, then a header line every 100 ms until the client goes.
  def self.trickling_headers(status)
    new(:trickle_headers, status)
  end

  # Accepts connections, then neither reads nor writes while it runs, so that a TLS handshake never completes.
  def self.mute
    new(:mute)
  end

  # Answers as answering does, over TLS with the context, such as one of tls_context.
  def self.over_tls(context, status, body)
    new(:answer, status, body, tls: context)
  end

  # A context with a certificate for the subject alternative name, such as "IP:127.0.0.1", that no authority signed.
  def self.tls_context(subject_alt_name)
    key = OpenSSL::PKey::EC.generate("prime256v1")
    certificate = OpenSSL::X509::Certificate.new
    certificate.version = 2
    certificate.serial = 1
    # A subject of its own, so that a trust store holding several of these finds the right one.
    subject = "/CN=LocalSiteverify #{OpenSSL::Random.random_bytes(8).unpack1("H*")}"
    certificate.subject = certificate.issuer = OpenSSL::X509::Name.parse(subject)
    certificate.public_key = key
    certificate.not_before = Time.now - 60
    certificate.not_after = Time.now + 3600
    extensions = OpenSSL::X509::ExtensionFactory.new(certificate, certificate)
    certificate.add_extension(extensions.create_extension("subjectAltName", subject_alt_name))
    certificate.sign(key, OpenSSL::Digest.new("SHA256"))

    context = OpenSSL::SSL::SSLContext.new
    context.cert = certificate
    context.key = key
    context
  end

  # An endpoint at a port of the loopback interface where nothing listens.
  def self.refusing_endpoint
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    server.close
    "http://127.0.0.1:#{port}/siteverify"
  end

  # When a trickling server found the connection closed, by the monotonic clock; nil while it is open.
  attr_reader :broken_at

  def initialize(mode, status = 0, body = "", tls: nil)
    @mode = mode
    @status = status
    @body = body
    @tls = tls
    @requests = []
    @lock = Mutex.new
    @closed = false
    @broken_at = nil
    @server = TCPServer.new("127.0.0.1", 0)
    @connections = []
    @acceptor = Thread.new { accept }
  end

  def requests
    @lock.synchronize { @requests.dup }
  end

  def endpoint
    "#{@tls ? "https" : "http"}://127.0.0.1:#{@server.addr[1]}/siteverify"
  end

  def close
    @closed = true
    @server.close
    @acceptor.join
    @connections.each(&:join)
  end

  private

  def accept
    until @closed
      begin
        socket = @server.accept
      rescue IOError, SystemCallError
        break
      end
      @connections << Thread.new(socket) { |connection| serve(connection) }
    end
  end

  def serve(socket)
    if @mode == :mute
      wait_until_closed
      return
    end

    if @tls
      socket = OpenSSL::SSL::SSLSocket.new(socket, @tls)
      socket.sync_close = true
      socket.accept
    end

    received = receive(socket)
    if received.nil?
      return
    end

    @lock.synchronize { @requests << received }
    respond(socket)
  rescue IOError, SystemCallError, OpenSSL::SSL::SSLError
    # The client went away, or refused the certificate.
  ensure
    socket.close
  end

  # nil when the client closes the connection without a request.
  def receive(socket)
    request_line = socket.gets("\r\n")
    if request_line.nil?
      return nil
    end

    method, path = request_line.split(" ")
    headers = {}
    while (line = socket.gets("\r\n")) != "\r\n"
      name, value = line.split(":", 2)
      headers[name.downcase] = value.strip
    end

    body = socket.read(headers.fetch("content-length", "0").to_i)
    pairs = URI.decode_www_form(body)
    form = pairs.to_h
    if form.size != pairs.size
      raise "a field was sent twice"
    end

    Received.new(method, path, headers["content-type"], form)
  end

  def respond(socket)
    case @mode
    when :answer
      socket.write("HTTP/1.1 #{@status} Status\r\nContent-Type: application/json\r\n" \
                   "Content-Length: #{@body.bytesize}\r\nConnection: close\r\n\r\n#{@body}")
    when :raw
      socket.write(@body)
    when :silent
      wait_until_closed
    when :stall
      socket.write(chunked_head + chunk(@body))
      wait_until_closed
    when :trickle
      socket.write(chunked_head + chunk(@body))
      trickle(socket) { chunk(" ") }
    when :trickle_headers
      socket.write("HTTP/1.1 #{@status} Status\r\n")
      trickle(socket) { "X-Wait: 1\r\n" }
    else
      raise ArgumentError, "unknown mode #{@mode}"
    end
  end

  def chunked_head
    "HTTP/1.1 #{@status} Status\r\nContent-Type: application/json\r\nTransfer-Encoding: chunked\r\n\r\n"
  end

  def chunk(data)
    "#{data.bytesize.to_s(16)}\r\n#{data}\r\n"
  end

  def wait_until_closed
    sleep(0.05) until @closed
  end

  def trickle(socket)
    until @closed
      sleep(0.1)
      socket.write(yield)
    end
  rescue IOError, SystemCallError
    @broken_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end

# A port of the loopback interface whose queue of connections is full, so that a connect to it never completes.
class FullBacklog
  def initialize
    @server = Socket.new(:INET, :STREAM)
    @server.bind(Addrinfo.tcp("127.0.0.1", 0))
    @server.listen(0)
    @fillers = Array.new(4) do
      filler = Socket.new(:INET, :STREAM)
      filler.connect_nonblock(@server.local_address, exception: false)
      filler
    end
  end

  def endpoint
    "http://127.0.0.1:#{@server.local_address.ip_port}/siteverify"
  end

  def close
    @fillers.each(&:close)
    @server.close
  end
end
