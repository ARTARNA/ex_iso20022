defmodule ISO20022.Camt053.ParserTest do
  use ExUnit.Case, async: true

  alias ISO20022.Camt053
  alias ISO20022.Camt053.{
    Account,
    Balance,
    BankTxCode,
    Document,
    Entry,
    EntryDetails,
    GroupHeader,
    Statement,
    TransactionDetails
  }

  @fixtures Path.expand("../../../fixtures", __DIR__)

  defp fixture(name), do: File.read!(Path.join(@fixtures, name))

  # ---------------------------------------------------------------------------
  # v02 fixture — two statements, simple entries
  # ---------------------------------------------------------------------------

  describe "camt.053.001.02 / two-statement document" do
    setup do
      {:ok, doc} = Camt053.parse(fixture("camt053_v02.xml"))
      %{doc: doc}
    end

    test "returns a Document struct", %{doc: doc} do
      assert %Document{} = doc
    end

    test "parses group header", %{doc: doc} do
      assert %GroupHeader{
               message_id: "MSG-2024-001",
               pagination: nil
             } = doc.group_header

      assert %DateTime{year: 2024, month: 1, day: 15} = doc.group_header.created_at
    end

    test "has two statements", %{doc: doc} do
      assert length(doc.statements) == 2
    end

    test "first statement metadata", %{doc: doc} do
      stmt = Enum.at(doc.statements, 0)
      assert stmt.id == "STMT-20240115-001"
      assert stmt.electronic_seq_number == 42
      assert %{from: %DateTime{}, to: %DateTime{}} = stmt.from_to_date
    end

    test "first statement account — IBAN", %{doc: doc} do
      acct = Enum.at(doc.statements, 0).account
      assert %Account{iban: "GB29NWBK60161331926819", currency: "GBP", servicer_bic: "NWBKGB2L"} = acct
      assert is_nil(acct.other_id)
    end

    test "second statement account — other ID", %{doc: doc} do
      acct = Enum.at(doc.statements, 1).account
      assert acct.iban == nil
      assert acct.other_id == "00012345678"
      assert acct.other_scheme == "BBAN"
      assert acct.currency == "EUR"
    end

    test "first statement has two balances", %{doc: doc} do
      balances = Enum.at(doc.statements, 0).balances
      assert length(balances) == 2
    end

    test "opening balance", %{doc: doc} do
      bal = Enum.find(Enum.at(doc.statements, 0).balances, &(&1.type == :opening_booked))
      assert bal.type == :opening_booked
      assert Decimal.equal?(bal.amount, Decimal.new("10000.00"))
      assert bal.currency == "GBP"
      assert bal.credit_debit == :credit
      assert bal.date == ~D[2024-01-14]
    end

    test "closing balance", %{doc: doc} do
      bal = Enum.find(Enum.at(doc.statements, 0).balances, &(&1.type == :closing_booked))
      assert Decimal.equal?(bal.amount, Decimal.new("10500.50"))
      assert bal.credit_debit == :credit
    end

    test "first statement has two entries", %{doc: doc} do
      assert length(Enum.at(doc.statements, 0).entries) == 2
    end

    test "credit entry", %{doc: doc} do
      entry = Enum.at(Enum.at(doc.statements, 0).entries, 0)
      assert %Entry{
               ref: "TXN-20240114-001",
               credit_debit: :credit,
               reversal: false,
               status: :booked,
               account_servicer_ref: "BANK-REF-001",
               additional_info: "Invoice payment from ACME Corp"
             } = entry

      assert Decimal.equal?(entry.amount, Decimal.new("750.00"))
      assert entry.currency == "GBP"
      assert entry.booking_date == ~D[2024-01-14]
      assert entry.value_date == ~D[2024-01-14]
    end

    test "debit entry", %{doc: doc} do
      entry = Enum.at(Enum.at(doc.statements, 0).entries, 1)
      assert entry.credit_debit == :debit
      assert Decimal.equal?(entry.amount, Decimal.new("249.50"))
    end

    test "bank transaction code parsed", %{doc: doc} do
      entry = Enum.at(Enum.at(doc.statements, 0).entries, 0)
      assert %BankTxCode{domain: "PMNT", family: "RCDT", sub_family: "ESCT"} = entry.bank_transaction_code
    end

    test "second statement has no entries", %{doc: doc} do
      assert Enum.at(doc.statements, 1).entries == []
    end
  end

  # ---------------------------------------------------------------------------
  # v08 fixture — pagination, TxDtls with UETR, structured remittance
  # ---------------------------------------------------------------------------

  describe "camt.053.001.08 / entry details and pagination" do
    setup do
      {:ok, doc} = Camt053.parse(fixture("camt053_v08.xml"))
      %{doc: doc}
    end

    test "pagination is parsed", %{doc: doc} do
      assert %{page_number: "1", last_page: true} = doc.group_header.pagination
    end

    test "statement account name is parsed", %{doc: doc} do
      assert Enum.at(doc.statements, 0).account.name == "Acme GmbH Operations Account"
    end

    test "three balances (OPBD, CLBD, CLAV)", %{doc: doc} do
      types = Enum.map(Enum.at(doc.statements, 0).balances, & &1.type)
      assert :opening_booked in types
      assert :closing_booked in types
      assert :closing_available in types
    end

    test "credit entry with TxDtls", %{doc: doc} do
      entry = Enum.at(Enum.at(doc.statements, 0).entries, 0)
      assert entry.credit_debit == :credit
      assert Decimal.equal?(entry.amount, Decimal.new("65000.00"))
      assert length(entry.details) == 1
      [details] = entry.details
      assert %EntryDetails{} = details
      assert length(details.transaction_details) == 1
    end

    test "TxDtls refs — UETR and end-to-end ID", %{doc: doc} do
      tx =
        doc.statements
        |> Enum.at(0)
        |> Map.fetch!(:entries)
        |> Enum.at(0)
        |> Map.fetch!(:details)
        |> Enum.at(0)
        |> Map.fetch!(:transaction_details)
        |> Enum.at(0)

      assert %TransactionDetails{} = tx
      assert tx.refs.uetr == "a26328e4-1c6a-4e9a-b8e1-2c7f3d9a0b1e"
      assert tx.refs.end_to_end_id == "E2E-INV-2024-0042"
      assert tx.refs.message_id == "PAIN001-20240130-7788"
    end

    test "TxDtls related parties", %{doc: doc} do
      tx = Enum.at(Enum.at(Enum.at(doc.statements, 0).entries, 0).details, 0).transaction_details |> Enum.at(0)
      assert tx.related_parties.debtor.name == "Widget Suppliers Ltd"
      assert tx.related_parties.debtor.iban == "GB29NWBK60161331926819"
      assert tx.related_parties.creditor.name == "Acme GmbH"
    end

    test "TxDtls related agents", %{doc: doc} do
      tx = Enum.at(Enum.at(Enum.at(doc.statements, 0).entries, 0).details, 0).transaction_details |> Enum.at(0)
      assert tx.related_agents.debtor_agent.bic == "NWBKGB2L"
      assert tx.related_agents.creditor_agent.bic == "COBADEFFXXX"
    end

    test "unstructured remittance info", %{doc: doc} do
      tx = Enum.at(Enum.at(Enum.at(doc.statements, 0).entries, 0).details, 0).transaction_details |> Enum.at(0)
      assert {:unstructured, "Invoice INV-2024-0042 payment"} = tx.remittance_info
    end

    test "structured remittance info (ISO creditor reference)", %{doc: doc} do
      tx = Enum.at(Enum.at(Enum.at(doc.statements, 0).entries, 1).details, 0).transaction_details |> Enum.at(0)
      assert {:structured, %{ref: "RF18539007547034", ref_type: "SCOR"}} = tx.remittance_info
    end

    test "value date differs from booking date (weekend scenario)", %{doc: doc} do
      entry = Enum.at(Enum.at(doc.statements, 0).entries, 1)
      assert entry.booking_date == ~D[2024-01-31]
      assert entry.value_date == ~D[2024-02-01]
    end
  end

  # ---------------------------------------------------------------------------
  # Batch fixture — one entry with 3 TxDtls, Btch block
  # ---------------------------------------------------------------------------

  describe "batch entry with multiple TransactionDetails" do
    setup do
      {:ok, doc} = Camt053.parse(fixture("camt053_batch.xml"))
      %{doc: doc}
    end

    test "entry has one EntryDetails block", %{doc: doc} do
      entry = Enum.at(Enum.at(doc.statements, 0).entries, 0)
      assert length(entry.details) == 1
    end

    test "batch block is parsed", %{doc: doc} do
      details = Enum.at(Enum.at(Enum.at(doc.statements, 0).entries, 0).details, 0)
      assert details.batch.message_id == "PAIN001-PAYROLL-20240331"
      assert details.batch.payment_info_id == "PAYROLL-MARCH-2024"
      assert details.batch.number_of_transactions == 3
    end

    test "three TransactionDetails within one EntryDetails", %{doc: doc} do
      txs = Enum.at(Enum.at(Enum.at(doc.statements, 0).entries, 0).details, 0).transaction_details
      assert length(txs) == 3
    end

    test "individual transaction amounts", %{doc: doc} do
      txs = Enum.at(Enum.at(Enum.at(doc.statements, 0).entries, 0).details, 0).transaction_details
      amounts = Enum.map(txs, & &1.amount)
      assert Enum.any?(amounts, &Decimal.equal?(&1, Decimal.new("5000.00")))
      assert Enum.any?(amounts, &Decimal.equal?(&1, Decimal.new("4500.00")))
      assert Enum.any?(amounts, &Decimal.equal?(&1, Decimal.new("3000.00")))
    end

    test "individual payee names", %{doc: doc} do
      txs = Enum.at(Enum.at(Enum.at(doc.statements, 0).entries, 0).details, 0).transaction_details
      names = Enum.map(txs, & get_in(&1.related_parties, [:creditor, :name]))
      assert "Alice Martin" in names
      assert "Bob Dupont" in names
      assert "Carol Lambert" in names
    end

    test "all transactions have unstructured remittance", %{doc: doc} do
      txs = Enum.at(Enum.at(Enum.at(doc.statements, 0).entries, 0).details, 0).transaction_details
      Enum.each(txs, fn tx ->
        assert {:unstructured, text} = tx.remittance_info
        assert String.contains?(text, "Salary March 2024")
      end)
    end

    test "batch total entry amount", %{doc: doc} do
      entry = Enum.at(Enum.at(doc.statements, 0).entries, 0)
      assert Decimal.equal?(entry.amount, Decimal.new("12500.00"))
      assert entry.credit_debit == :debit
    end
  end

  # ---------------------------------------------------------------------------
  # ISO20022 top-level dispatcher
  # ---------------------------------------------------------------------------

  describe "ISO20022.parse/1 dispatcher" do
    test "dispatches camt.053 to Camt053 parser" do
      xml = fixture("camt053_v02.xml")
      assert {:ok, %Document{}} = ISO20022.parse(xml)
    end
  end

  # ---------------------------------------------------------------------------
  # Error cases
  # ---------------------------------------------------------------------------

  describe "error handling" do
    test "returns parse_error for malformed XML" do
      assert {:error, {:parse_error, _}} = Camt053.parse("<not valid xml <<")
    end

    test "returns unsupported_version for non-camt namespace" do
      xml = """
      <?xml version="1.0"?>
      <Document xmlns="urn:iso:std:iso:20022:tech:xsd:pain.001.001.09">
        <CstmrCdtTrfInitn/>
      </Document>
      """
      assert {:error, {:unsupported_version, _}} = Camt053.parse(xml)
    end

    test "returns missing_required_field when MsgId absent" do
      xml = """
      <?xml version="1.0"?>
      <Document xmlns="urn:iso:std:iso:20022:tech:xsd:camt.053.001.08">
        <BkToCstmrStmt>
          <GrpHdr>
            <CreDtTm>2024-01-01T00:00:00Z</CreDtTm>
          </GrpHdr>
        </BkToCstmrStmt>
      </Document>
      """
      assert {:error, {:missing_required_field, [:group_header, :message_id]}} = Camt053.parse(xml)
    end

    test "returns missing_required_field when BkToCstmrStmt absent" do
      xml = """
      <?xml version="1.0"?>
      <Document xmlns="urn:iso:std:iso:20022:tech:xsd:camt.053.001.08">
      </Document>
      """
      assert {:error, {:missing_required_field, [:bk_to_cstmr_stmt]}} = Camt053.parse(xml)
    end

    test "parse!/1 raises ParseError on failure" do
      assert_raise ISO20022.ParseError, fn ->
        Camt053.parse!("<bad/>")
      end
    end

    test "parse!/1 returns document on success" do
      doc = Camt053.parse!(fixture("camt053_v02.xml"))
      assert %Document{} = doc
    end

    test "accepts document without xmlns (no namespace)" do
      xml = """
      <?xml version="1.0"?>
      <Document>
        <BkToCstmrStmt>
          <GrpHdr>
            <MsgId>NO-NS-001</MsgId>
            <CreDtTm>2024-01-01T00:00:00Z</CreDtTm>
          </GrpHdr>
          <Stmt>
            <Id>STMT-001</Id>
            <Acct>
              <Id><IBAN>DE89370400440532013000</IBAN></Id>
              <Ccy>EUR</Ccy>
            </Acct>
            <Bal>
              <Tp><CdOrPrtry><Cd>OPBD</Cd></CdOrPrtry></Tp>
              <Amt Ccy="EUR">0.00</Amt>
              <CdtDbtInd>CRDT</CdtDbtInd>
              <Dt><Dt>2024-01-01</Dt></Dt>
            </Bal>
            <Bal>
              <Tp><CdOrPrtry><Cd>CLBD</Cd></CdOrPrtry></Tp>
              <Amt Ccy="EUR">0.00</Amt>
              <CdtDbtInd>CRDT</CdtDbtInd>
              <Dt><Dt>2024-01-01</Dt></Dt>
            </Bal>
          </Stmt>
        </BkToCstmrStmt>
      </Document>
      """
      assert {:ok, %Document{}} = Camt053.parse(xml)
    end
  end

  # ---------------------------------------------------------------------------
  # Balance type coverage
  # ---------------------------------------------------------------------------

  describe "Balance.parse_type/1" do
    alias ISO20022.Camt053.Balance

    test "known codes" do
      assert Balance.parse_type("OPBD") == :opening_booked
      assert Balance.parse_type("CLBD") == :closing_booked
      assert Balance.parse_type("CLAV") == :closing_available
      assert Balance.parse_type("ITBD") == :interim_booked
      assert Balance.parse_type("ITAV") == :interim_available
      assert Balance.parse_type("FWAV") == :forward_available
    end

    test "unknown code returns tagged tuple" do
      assert Balance.parse_type("XYZW") == {:other, "XYZW"}
    end
  end
end
