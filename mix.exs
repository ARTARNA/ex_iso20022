defmodule ISO20022.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/ARTARNA/ex_iso20022"

  def project do
    [
      app: :ex_iso20022,
      version: @version,
      elixir: "~> 1.14",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      description: description(),
      package: package(),
      docs: docs(),
      name: "ISO20022",
      source_url: @source_url
    ]
  end

  def application do
    [
      extra_applications: [:logger]
    ]
  end

  defp deps do
    [
      {:saxy, "~> 1.6"},
      {:decimal, "~> 2.1"},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false}
    ]
  end

  defp description do
    "ISO 20022 message parsing for Elixir. Covers camt.053 (Bank to Customer Statement) " <>
      "with typed structs and clean tagged-tuple APIs."
  end

  defp package do
    [
      licenses: ["MIT"],
      links: %{"GitHub" => @source_url},
      maintainers: []
    ]
  end

  defp docs do
    [
      main: "readme",
      extras: ["README.md"]
    ]
  end
end
