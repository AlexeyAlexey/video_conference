defmodule StreamServer.PackageStreamHandler.PackageTest do
  use ExUnit.Case, async: true

  alias StreamServer.PackageStreamHandler.Package

  test "a package split across stream chunks is buffered and emitted whole" do
    stream_part1 =
      <<77, 83, 21::size(4)-unit(8), 3::8, "waiting_time_expired", 77, 83, 0, 0, 0, 21>>

    stream_part2 = <<3::8, "waiting_time_expired", 77, 83>>

    binary_extension = <<123::size(4)-unit(8)>>

    # Only the first (complete) package is emitted. The in-progress second
    # package stays in the buffer — a partial package is never emitted so that
    # broadcasts from other senders can not be interleaved between its head
    # and its tail.
    assert {<<77, 83, 69, 25::size(4)-unit(8), 123::size(4)-unit(8), 3::8,
              "waiting_time_expired">>, buffer, leftover_bytes} =
             Package.expand_with(stream_part1, binary_extension)

    assert buffer == <<77, 83, 0, 0, 0, 21>>
    assert leftover_bytes == 0

    assert {<<77, 83, 69, 25::size(4)-unit(8), 123::size(4)-unit(8), 3::8,
              "waiting_time_expired">>, buffer, leftover_bytes} =
             Package.expand_with(stream_part2, binary_extension, buffer, leftover_bytes)

    assert buffer == <<77, 83>>
    assert leftover_bytes == 0
  end

  describe "Buffer. move to the buffer the rest of the stream that can be considered as beginning of the next package" do
    test "77 (magic 1) and 83 (magic 2) is the rest of the stream" do
      stream = <<77, 83, 21::size(4)-unit(8), 3::8, "waiting_time_expired", 77, 83>>

      binary_extension = <<123::size(4)-unit(8)>>

      assert {<<77, 83, 69, 25::size(4)-unit(8), 123::size(4)-unit(8), 3::8,
                "waiting_time_expired">>, buffer, leftover_bytes} =
               Package.expand_with(stream, binary_extension)

      assert buffer == <<77, 83>>
      assert leftover_bytes == 0
    end

    test "77 magic 1 is the rest of the stream" do
      stream = <<77, 83, 21::size(4)-unit(8), 3::8, "waiting_time_expired", 77>>

      binary_extension = <<123::size(4)-unit(8)>>

      assert {<<77, 83, 69, 25::size(4)-unit(8), 123::size(4)-unit(8), 3::8,
                "waiting_time_expired">>, buffer, leftover_bytes} =
               Package.expand_with(stream, binary_extension)

      assert buffer == <<77>>
      assert leftover_bytes == 0
    end

    test "77 (magic 1) and 83 (magic 2) and part of payload length is the rest of the stream" do
      stream = <<0, 77, 83, 21::size(4)-unit(8), 3::8, "waiting_time_expired", 77, 83, 0, 0>>

      binary_extension = <<123::size(4)-unit(8)>>

      assert {<<0, 77, 83, 69, 25::size(4)-unit(8), 123::size(4)-unit(8), 3::8,
                "waiting_time_expired">>, buffer, leftover_bytes} =
               Package.expand_with(stream, binary_extension)

      assert buffer == <<77, 83, 0, 0>>
      assert leftover_bytes == 0
    end
  end

  test "" do
    binary_extension = <<123::size(4)-unit(8)>>

    assert {<<77, 83, 69, 25::size(4)-unit(8), 123::size(4)-unit(8), 3::8,
              "waiting_time_expired">>, <<77, 83>>, 0} =
             <<77, 83, 21::32, 3::8, "waiting_time_expired", 77, 83>>
             |> Package.expand_with(binary_extension)

    assert {<<77, 83, 69, 25::size(4)-unit(8), 123::size(4)-unit(8), 3::8,
              "waiting_time_expired">>, <<>>, 0} =
             <<77, 83, 21::32, 3::8, "waiting_time_expired">>
             |> Package.expand_with(binary_extension)

    assert {<<>>, <<77, 83, 0, 0, 0, 21, 3::8>>, 0} =
             <<77, 83, 21::32, 3::8>>
             |> Package.expand_with(binary_extension)

    assert {<<>>, <<77, 83, 0, 0, 0, 21>>, 0} =
             <<77, 83, 0, 0, 0, 21>>
             |> Package.expand_with(binary_extension)

    assert {<<>>, <<77, 83, 0, 0, 0>>, 0} =
             <<77, 83, 0, 0, 0>>
             |> Package.expand_with(binary_extension)

    assert {<<>>, <<77, 83>>, 0} =
             <<77, 83>>
             |> Package.expand_with(binary_extension)

    assert {<<77, 0, 5, 6>>, <<>>, 0} =
             <<77, 0, 5, 6>>
             |> Package.expand_with(binary_extension)
  end

  describe "expand_with when buffer is a parameter" do
    test "buffered part of previous stream is used to parse next" do
      stream = <<0, 77, 83, 21::size(4)-unit(8), 3::8, "waiting_time_expired", 77, 83, 0, 0>>

      binary_extension = <<123::size(4)-unit(8)>>

      assert {<<0, 77, 83, 69, 25::size(4)-unit(8), 123::size(4)-unit(8), 3::8,
                "waiting_time_expired">>, buffer, leftover_bytes} =
               Package.expand_with(stream, binary_extension)

      assert buffer == <<77, 83, 0, 0>>

      next_stream_part = <<0, 21, 3::8, "waiting_time_expired">>

      assert {<<77, 83, 69, 25::size(4)-unit(8), 123::size(4)-unit(8), 3::8,
                "waiting_time_expired">>, buffer, leftover_bytes} =
               Package.expand_with(next_stream_part, binary_extension, buffer, leftover_bytes)

      assert buffer == <<>>
      assert leftover_bytes == 0
    end

    test "buffer is empty" do
      stream = <<0, 77, 83, 21::size(4)-unit(8), 3::8, "waiting_time_expired", 77, 83, 0, 0>>

      binary_extension = <<123::size(4)-unit(8)>>
      leftover_bytes = 0

      buffer = <<>>

      assert {<<0, 77, 83, 69, 25::size(4)-unit(8), 123::size(4)-unit(8), 3::8,
                "waiting_time_expired">>, buffer, leftover_bytes} =
               Package.expand_with(stream, binary_extension, buffer, leftover_bytes)

      assert buffer == <<77, 83, 0, 0>>
      assert leftover_bytes == 0
    end
  end

  describe "package split across more than two stream chunks" do
    test "nothing is emitted until the package is complete" do
      payload = :binary.copy(<<9>>, 60)
      package = <<77, 83, 60::32, payload::binary>>

      # chunk1 = header + 10 payload bytes; chunk2 = 20 tail bytes;
      # chunk3 = remaining 30 tail bytes
      <<chunk1::binary-size(16), chunk2::binary-size(20), chunk3::binary>> = package

      binary_extension = <<0, 0, 0, 7>>

      {out1, buffer1, leftover1} = Package.expand_with(chunk1, binary_extension, <<>>, 0)
      assert out1 == <<>>
      assert buffer1 == <<77, 83, 60::32, :binary.copy(<<9>>, 10)::binary>>
      assert leftover1 == 0

      {out2, buffer2, leftover2} =
        Package.expand_with(chunk2, binary_extension, buffer1, leftover1)

      assert out2 == <<>>
      assert buffer2 == <<77, 83, 60::32, :binary.copy(<<9>>, 30)::binary>>
      assert leftover2 == 0

      {out3, buffer3, leftover3} =
        Package.expand_with(chunk3, binary_extension, buffer2, leftover2)

      assert out3 ==
               <<77, 83, 69, 64::size(4)-unit(8), binary_extension::binary, payload::binary>>

      assert buffer3 == <<>>
      assert leftover3 == 0
    end

    test "payload bytes containing the magic prefix are not re-parsed" do
      payload = :binary.copy(<<77, 83, 9>>, 20)
      package = <<77, 83, 60::32, payload::binary>>

      <<chunk1::binary-size(16), chunk2::binary-size(20), chunk3::binary>> = package

      binary_extension = <<0, 0, 0, 7>>

      {out1, buffer1, leftover1} = Package.expand_with(chunk1, binary_extension, <<>>, 0)
      assert out1 == <<>>

      {out2, buffer2, leftover2} =
        Package.expand_with(chunk2, binary_extension, buffer1, leftover1)

      assert out2 == <<>>

      {out3, buffer3, leftover3} =
        Package.expand_with(chunk3, binary_extension, buffer2, leftover2)

      assert out3 ==
               <<77, 83, 69, 64::size(4)-unit(8), binary_extension::binary, payload::binary>>

      assert buffer3 == <<>>
      assert leftover3 == 0
    end
  end

  describe "buffer exceeds 0.5 Mb" do
    test "buffer is dropped to init values" do
      oversized_buffer = :binary.copy(<<0>>, 512 * 1024 + 1)
      stream = <<77, 83, 0, 0, 0, 0>>
      binary_extension = <<123::size(4)-unit(8)>>

      assert {<<77, 83, 69, 4::size(4)-unit(8), ^binary_extension::binary>>, <<>>, 0} =
               Package.expand_with(stream, binary_extension, oversized_buffer, 999_999)
    end
  end
end
