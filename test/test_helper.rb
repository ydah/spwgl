# SPDX-License-Identifier: MIT

require "minitest/autorun"

module SpwglTestAssertions
  def assert_array_in_delta(expected, actual, delta = 0.000001)
    assert_equal expected.length, actual.length
    expected.zip(actual).each_with_index do |(expected_value, actual_value), index|
      assert_in_delta expected_value, actual_value, delta, "element #{index}"
    end
  end
end

Minitest::Test.include SpwglTestAssertions

$LOAD_PATH.unshift(File.expand_path("../runtime/ruby", __dir__))
$LOAD_PATH.unshift(File.expand_path("../compiler", __dir__))
