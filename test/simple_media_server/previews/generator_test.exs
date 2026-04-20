defmodule SimpleMediaServer.Previews.GeneratorTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Previews.Generator

  test "formats float duration arguments without scientific notation" do
    assert Generator.format_duration_arg(0.2) == "0.2"
    assert Generator.format_duration_arg(1.25) == "1.25"
    assert Generator.format_duration_arg(2.0) == "2"
  end
end
