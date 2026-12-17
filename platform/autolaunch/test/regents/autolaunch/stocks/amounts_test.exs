defmodule Regents.Autolaunch.Stocks.AmountsTest do
  use ExUnit.Case, async: true

  alias Regents.Autolaunch.Stocks.Amounts

  describe "grouped/1" do
    test "groups positive integers and decimals with thousands commas" do
      assert Amounts.grouped("0") == "0"
      assert Amounts.grouped("123") == "123"
      assert Amounts.grouped("1234") == "1,234"
      assert Amounts.grouped("1234567") == "1,234,567"
      assert Amounts.grouped("1234567.89") == "1,234,567.89"
    end

    test "preserves leading minus without inserting a comma after the sign" do
      assert Amounts.grouped("-1") == "-1"
      assert Amounts.grouped("-123") == "-123"
      assert Amounts.grouped("-1234") == "-1,234"
      assert Amounts.grouped("-1234567") == "-1,234,567"
      assert Amounts.grouped("-1234.56") == "-1,234.56"
      refute Amounts.grouped("-123") == "-,123"
    end
  end
end
