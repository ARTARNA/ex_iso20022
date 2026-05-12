defmodule ISO20022.Camt053.GoldmanSachsTest do
  use ExUnit.Case, async: true

  alias ISO20022.Camt053
  alias ISO20022.Camt053.{Account, Balance, Document, Entry, GroupHeader, Statement, TransactionDetails}

  @fixtures Path.expand("../../../fixtures", __DIR__)

  defp fixture(name), do: File.read!(Path.join(@fixtures, name))

  setup_all do
    {:ok, doc} = Camt053.parse(fixture("goldman_sachs_virtual_account.xml"))
    %{doc: doc}
  end

  # ---------------------------------------------------------------------------
  # Top-level document shape
  # ---------------------------------------------------------------------------

  describe "document structure" do
    test "parses successfully as a Document", %{doc: doc} do
      assert %Document{} = doc
    end

    test "has six statements", %{doc: doc} do
      assert length(doc.statements) == 6
    end
  end

  # ---------------------------------------------------------------------------
  # GroupHeader: MsgRcpt
  # ---------------------------------------------------------------------------

  describe "group header" do
    test "message ID", %{doc: doc} do
      assert doc.group_header.message_id == "9327649450"
    end

    test "created_at parsed correctly", %{doc: doc} do
      assert %DateTime{year: 2023, month: 10, day: 20} = doc.group_header.created_at
    end

    test "message_recipient is parsed", %{doc: doc} do
      rcpt = doc.group_header.message_recipient
      assert rcpt != nil
      assert rcpt.name == "Frankfurt VIA Client"
      assert rcpt.id == "b22c3d"
    end
  end

  # ---------------------------------------------------------------------------
  # LglSeqNb alongside ElctrncSeqNb
  # ---------------------------------------------------------------------------

  describe "statement sequence numbers" do
    test "ElctrncSeqNb and LglSeqNb both parsed on parent DDA", %{doc: doc} do
      parent_dda = Enum.find(doc.statements, &(&1.id == "9813809250"))
      assert parent_dda.electronic_seq_number == 14_766
      assert parent_dda.legal_seq_number == 14_766
    end

    test "LglSeqNb differs when out of order (last stmt has lower seq)", %{doc: doc} do
      last = Enum.find(doc.statements, &(&1.id == "9813809200"))
      assert last.electronic_seq_number == 14_765
      assert last.legal_seq_number == 14_765
    end
  end

  # ---------------------------------------------------------------------------
  # Non-IBAN accounts (all accounts use <Othr><Id>)
  # ---------------------------------------------------------------------------

  describe "non-IBAN accounts" do
    test "all accounts have nil IBAN", %{doc: doc} do
      Enum.each(doc.statements, fn stmt ->
        assert stmt.account.iban == nil,
               "Expected nil IBAN for stmt #{stmt.id}, got #{stmt.account.iban}"
      end)
    end

    test "parent DDA account other_id", %{doc: doc} do
      acct = Enum.find(doc.statements, &(&1.id == "9813809250")).account
      assert acct.other_id == "5000007775"
    end

    test "accounts carry servicer_name", %{doc: doc} do
      acct = Enum.find(doc.statements, &(&1.id == "9813809250")).account
      assert acct.servicer_name == "Goldman Sachs Bank"
      assert acct.servicer_bic == "ZYTADEF0"
    end
  end

  # ---------------------------------------------------------------------------
  # Proprietary account types
  # ---------------------------------------------------------------------------

  describe "proprietary account types" do
    test "parent DDA account type IBDA_DDA", %{doc: doc} do
      stmt = Enum.find(doc.statements, &(&1.id == "9813809250"))
      assert stmt.account.type == "IBDA_DDA"
    end

    test "VIRTUAL_SUSPENSE account type", %{doc: doc} do
      stmt = Enum.find(doc.statements, &(&1.id == "9813809300"))
      assert stmt.account.type == "VIRTUAL_SUSPENSE"
    end

    test "VIRTUAL_INTEREST account type", %{doc: doc} do
      stmt = Enum.find(doc.statements, &(&1.id == "9813809350"))
      assert stmt.account.type == "VIRTUAL_INTEREST"
    end

    test "VIRTUAL_FEE account type", %{doc: doc} do
      stmt = Enum.find(doc.statements, &(&1.id == "9813809400"))
      assert stmt.account.type == "VIRTUAL_FEE"
    end

    test "VIRTUAL account type (two instances)", %{doc: doc} do
      virtual_stmts = Enum.filter(doc.statements, &(&1.account.type == "VIRTUAL"))
      assert length(virtual_stmts) == 2
    end

    test "USD Escrow DDA has IBDA_DDA type", %{doc: doc} do
      stmt = Enum.find(doc.statements, &(&1.id == "9813809200"))
      assert stmt.account.type == "IBDA_DDA"
      assert stmt.account.currency == "USD"
    end
  end

  # ---------------------------------------------------------------------------
  # OPAV balance type
  # ---------------------------------------------------------------------------

  describe "OPAV (opening available) balance type" do
    test "opening available balance is parsed on parent DDA", %{doc: doc} do
      stmt = Enum.find(doc.statements, &(&1.id == "9813809250"))
      opav = Enum.find(stmt.balances, &(&1.type == :opening_available))
      assert opav != nil
      assert Decimal.equal?(opav.amount, Decimal.new("0.00"))
      assert opav.credit_debit == :credit
    end

    test "each statement with 4 balances includes OPBD, OPAV, CLBD, CLAV", %{doc: doc} do
      stmt = Enum.find(doc.statements, &(&1.id == "9813809250"))
      types = Enum.map(stmt.balances, & &1.type)
      assert :opening_booked in types
      assert :opening_available in types
      assert :closing_booked in types
      assert :closing_available in types
    end
  end

  # ---------------------------------------------------------------------------
  # Balance dates use <DtTm> not <Dt>
  # ---------------------------------------------------------------------------

  describe "balance dates with DtTm" do
    test "opening balance date parsed from DtTm", %{doc: doc} do
      stmt = Enum.find(doc.statements, &(&1.id == "9813809250"))
      opbd = Enum.find(stmt.balances, &(&1.type == :opening_booked))
      assert opbd.date == ~D[2023-10-18]
    end

    test "closing balance date parsed from DtTm", %{doc: doc} do
      stmt = Enum.find(doc.statements, &(&1.id == "9813809250"))
      clbd = Enum.find(stmt.balances, &(&1.type == :closing_booked))
      assert clbd.date == ~D[2023-10-19]
    end
  end

  # ---------------------------------------------------------------------------
  # TxsSummry block
  # ---------------------------------------------------------------------------

  describe "transactions_summary" do
    test "parent DDA has transactions_summary", %{doc: doc} do
      stmt = Enum.find(doc.statements, &(&1.id == "9813809250"))
      assert stmt.transactions_summary != nil
    end

    test "total entries count and sum", %{doc: doc} do
      smry = Enum.find(doc.statements, &(&1.id == "9813809250")).transactions_summary
      assert smry.total_entries.count == 3
      assert Decimal.equal?(smry.total_entries.sum, Decimal.new("12000.0000"))
      assert smry.total_entries.credit_debit == :credit
    end

    test "total credit entries", %{doc: doc} do
      smry = Enum.find(doc.statements, &(&1.id == "9813809250")).transactions_summary
      assert smry.total_credit_entries.count == 3
      assert Decimal.equal?(smry.total_credit_entries.sum, Decimal.new("12000.0000"))
    end

    test "total debit entries (zero)", %{doc: doc} do
      smry = Enum.find(doc.statements, &(&1.id == "9813809250")).transactions_summary
      assert smry.total_debit_entries.count == 0
      assert Decimal.equal?(smry.total_debit_entries.sum, Decimal.new("0.0000"))
    end

    test "interest account with no entries has nil transactions_summary", %{doc: doc} do
      stmt = Enum.find(doc.statements, &(&1.id == "9813809350"))
      assert stmt.transactions_summary == nil
    end
  end

  # ---------------------------------------------------------------------------
  # Entry booking dates use <DtTm>, value dates use <Dt>
  # ---------------------------------------------------------------------------

  describe "mixed date formats in entries" do
    test "booking_date from DtTm element", %{doc: doc} do
      entry = Enum.at(Enum.find(doc.statements, &(&1.id == "9813809250")).entries, 0)
      assert entry.booking_date == ~D[2023-10-19]
    end

    test "value_date from Dt element", %{doc: doc} do
      entry = Enum.at(Enum.find(doc.statements, &(&1.id == "9813809250")).entries, 0)
      assert entry.value_date == ~D[2023-10-19]
    end
  end

  # ---------------------------------------------------------------------------
  # Bank transaction code: both Domn and Prtry present
  # ---------------------------------------------------------------------------

  describe "bank transaction code with proprietary alongside ISO domain" do
    test "ISO domain/family/sub-family parsed", %{doc: doc} do
      entry = Enum.at(Enum.find(doc.statements, &(&1.id == "9813809250")).entries, 0)
      btc = entry.bank_transaction_code
      assert btc.domain == "PMNT"
      assert btc.family == "RCDT"
      assert btc.sub_family == "DMCT"
    end

    test "proprietary code also parsed", %{doc: doc} do
      entry = Enum.at(Enum.find(doc.statements, &(&1.id == "9813809250")).entries, 0)
      assert entry.bank_transaction_code.proprietary_code == "Incoming Wire"
    end
  end

  # ---------------------------------------------------------------------------
  # AmtDtls in TxDtls (GS uses <AmtDtls><TxAmt><Amt>) instead of bare <Amt>
  # ---------------------------------------------------------------------------

  describe "TxDtls amount via AmtDtls" do
    test "transaction amount extracted from AmtDtls/TxAmt", %{doc: doc} do
      tx =
        Enum.find(doc.statements, &(&1.id == "9813809250")).entries
        |> Enum.at(0)
        |> Map.fetch!(:details)
        |> Enum.at(0)
        |> Map.fetch!(:transaction_details)
        |> Enum.at(0)

      assert %TransactionDetails{} = tx
      assert Decimal.equal?(tx.amount, Decimal.new("4000.00"))
      assert tx.currency == "EUR"
    end
  end

  # ---------------------------------------------------------------------------
  # AddtlTxInf in TxDtls
  # ---------------------------------------------------------------------------

  describe "additional transaction info" do
    test "AddtlTxInf is captured", %{doc: doc} do
      tx =
        Enum.find(doc.statements, &(&1.id == "9813809250")).entries
        |> Enum.at(0)
        |> Map.fetch!(:details)
        |> Enum.at(0)
        |> Map.fetch!(:transaction_details)
        |> Enum.at(0)

      assert tx.additional_tx_info != nil
      assert String.contains?(tx.additional_tx_info, "GS0DIWEJSJL95GP")
      assert String.contains?(tx.additional_tx_info, "GI2329200003841")
    end
  end

  # ---------------------------------------------------------------------------
  # Refs: TxId and AcctSvcrRef (GS uses these instead of UETR)
  # ---------------------------------------------------------------------------

  describe "transaction refs" do
    test "TxId and AcctSvcrRef parsed", %{doc: doc} do
      tx =
        Enum.find(doc.statements, &(&1.id == "9813809250")).entries
        |> Enum.at(0)
        |> Map.fetch!(:details)
        |> Enum.at(0)
        |> Map.fetch!(:transaction_details)
        |> Enum.at(0)

      assert tx.refs.tx_id == "GI2329200003841"
      assert tx.refs.account_servicer_ref == "GI2329200003841"
      assert tx.refs.end_to_end_id == "GS0DIWEJSJL95GP"
      assert tx.refs.uetr == nil
    end
  end

  # ---------------------------------------------------------------------------
  # Related parties: non-IBAN debtor account
  # ---------------------------------------------------------------------------

  describe "related parties with non-IBAN debtor account" do
    test "debtor name", %{doc: doc} do
      tx =
        Enum.find(doc.statements, &(&1.id == "9813809250")).entries
        |> Enum.at(0)
        |> Map.fetch!(:details)
        |> Enum.at(0)
        |> Map.fetch!(:transaction_details)
        |> Enum.at(0)

      assert tx.related_parties.debtor.name == "DVBA"
    end

    test "debtor account uses other_id not IBAN", %{doc: doc} do
      tx =
        Enum.find(doc.statements, &(&1.id == "9813809250")).entries
        |> Enum.at(0)
        |> Map.fetch!(:details)
        |> Enum.at(0)
        |> Map.fetch!(:transaction_details)
        |> Enum.at(0)

      assert tx.related_parties.debtor.iban == nil
      assert tx.related_parties.debtor.other_id == "75167163727"
    end
  end

  # ---------------------------------------------------------------------------
  # Multi-statement document: 3 entries on parent DDA, others 0 or 1
  # ---------------------------------------------------------------------------

  describe "multi-statement entry distribution" do
    test "parent DDA has 3 entries", %{doc: doc} do
      stmt = Enum.find(doc.statements, &(&1.id == "9813809250"))
      assert length(stmt.entries) == 3
    end

    test "interest and fee accounts have no entries", %{doc: doc} do
      no_entry_ids = ["9813809350", "9813809400", "9813809200"]
      Enum.each(no_entry_ids, fn id ->
        stmt = Enum.find(doc.statements, &(&1.id == id))
        assert stmt.entries == [], "Expected no entries for stmt #{id}"
      end)
    end

    test "suspense and virtual accounts each have 1 entry", %{doc: doc} do
      one_entry_ids = ["9813809300", "9813809450", "9813809500"]
      Enum.each(one_entry_ids, fn id ->
        stmt = Enum.find(doc.statements, &(&1.id == id))
        assert length(stmt.entries) == 1, "Expected 1 entry for stmt #{id}"
      end)
    end
  end
end
