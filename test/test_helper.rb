# frozen_string_literal: true

LIBRARY = File.expand_path("../lib", __dir__)
TESTS = __dir__

# A warning of the library fails the suite, so that none reaches the logs of integrators.
Warning.singleton_class.prepend(Module.new do
  def warn(message, category: nil, **options)
    if message.include?(LIBRARY)
      raise "the library warned: #{message}"
    end

    super
  end
end)

# CI runs the suite with other versions of json than the one Ruby ships.
if ENV["JSON_VERSION"]
  gem "json", ENV["JSON_VERSION"]
end

require "minitest/autorun"
require "captchafox"
require "local_siteverify"

module Support
  # The exception a block raised, and what logs and error trackers can show of it.
  Raised = Data.define(:error, :exposed)

  SECRET = "ok_11111111000000001111111100000000"

  # Runs the block and fails when it takes longer, instead of letting a timeout that does not take effect hang.
  def bounded(seconds, &block)
    thread = Thread.new(&block)
    thread.report_on_exception = false
    unless thread.join(seconds)
      thread.kill
      flunk("the call did not end within #{seconds} seconds")
    end

    thread.value
  end

  # The exception the block raises, with its messages and those of its causes, and the local variables and receivers
  # of the frames outside the tests that error trackers record: the frame where each exception of the chain is
  # raised, and every frame the exception itself passes on its way out of the block.
  def raised(&block)
    events = []
    trace = TracePoint.new(:raise, :return, :b_return) do |point|
      events << [point.event, point.event == :raise ? point.raised_exception : nil, point.binding]
    end

    error = nil
    begin
      trace.enable(target_thread: Thread.current, &block)
    rescue Exception => e
      error = e
    end
    if error.nil?
      flunk("the block raised no exception")
    end

    Raised.new(error, exposed(error, events))
  end

  def client_of(server, timeout: 2)
    client = CaptchaFox::Client.new(SECRET, timeout: timeout)
    client.instance_variable_set(:@endpoint, URI(server.endpoint))
    client
  end

  private

  def exposed(error, events)
    chain = []
    cause = error
    until cause.nil? || chain.include?(cause)
      chain << cause
      cause = cause.cause
    end

    bindings = []
    chain.each do |exception|
      raising = events.find { |event, raised, _| event == :raise && raised.equal?(exception) }
      bindings << raising&.last
    end
    start = events.index { |event, raised, _| event == :raise && raised.equal?(error) }
    if start.nil?
      flunk("the raise of #{error.class} was not traced")
    end

    events.drop(start).each do |event, _, binding|
      if event != :raise
        bindings << binding
      end
    end

    texts = chain.flat_map { |exception| [exception.full_message(highlight: false), exception.inspect] }
    bindings.compact.uniq.each do |binding|
      if File.expand_path(binding.source_location.first).start_with?(TESTS)
        next
      end

      texts << "receiver: #{shown(binding.receiver)}"
      binding.local_variables.each do |name|
        texts << "#{name}: #{shown(binding.local_variable_get(name))}"
      end
    end
    texts.join("\n")
  end

  def shown(value)
    value.inspect
  rescue StandardError => e
    "<inspect raised #{e.class}>"
  end
end
