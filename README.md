# trnch contracts

Smart contracts of [trnch](https://trnch.fun), the non-custodial trading terminal on Robinhood Chain: best-of-8-router quotes, a rug and honeypot check on every new token (the Heat), and Earn on Morpho.

All trading logic stays off-chain. These contracts only record public facts so that anyone can verify them.

## Contracts

| Contract | Purpose | Robinhood Chain (4663) |
|---|---|---|
| `TrnchTiaAnchor` | Anchors the daily SHA-256 root of the public TIA track record, once per UTC day, so the record cannot be rewritten afterwards. | [`0x9d354891Df149B93293262B91161a10b61c884A3`](https://robinhoodchain.blockscout.com/address/0x9d354891df149b93293262b91161a10b61c884a3) |
| `TrnchHeatAnchor` | Anchors the Merkle root of the Heat ranking every 5 minutes, so each ranking can be verified afterwards. | [`0x0f070f1BEab8Fb5fC703d0af994B1e5FECBd49A5`](https://robinhoodchain.blockscout.com/address/0x0f070f1beab8fb5fc703d0af994b1e5fecbd49a5) |
| `TrnchExclusionRegistry` | Public registry of the tokens trnch keeps out of the Heat, with their public category, queryable by any app. | [`0x4eB7399C64780c1026bBEa809fa3f59fceC6229d`](https://robinhoodchain.blockscout.com/address/0x4eb7399c64780c1026bbea809fa3f59fcec6229d) |
| `TrnchLsp` | Long Short Pair on stock prices, collateralised in USDG: 1 USDG mints 1 Long + 1 Short, settled on the Chainlink TWAP of the last hour. | not deployed |
| `TrnchLspToken` | ERC-20 of each Long and Short side, minted and burned only by `TrnchLsp`. | not deployed |

The deployed source is verified on Blockscout. Files here are byte-for-byte the deployed source.

## Build and test

Requires [Foundry](https://getfoundry.sh).

```sh
forge install foundry-rs/forge-std@v1.16.2 OpenZeppelin/openzeppelin-contracts@v5.7.0 --no-git
forge test
```

## Security

- Owner: a Safe multisig, two-step ownership, renounce disabled.
- Publisher: one dedicated hot key per contract, rotatable by the owner.
  - `TrnchExclusionRegistry`: [`0xC0d0F6df65489dB48891A4958e2D16a4fD4FDbfc`](https://robinhoodchain.blockscout.com/address/0xc0d0f6df65489db48891a4958e2d16a4fd4fdbfc)
  - `TrnchHeatAnchor`: [`0x19fd618ea39b071c81d946dB7D3443942297254e`](https://robinhoodchain.blockscout.com/address/0x19fd618ea39b071c81d946db7d3443942297254e)
  - `TrnchTiaAnchor`: [`0x6197151D178F35b9E5538A09df245EC7cC816692`](https://robinhoodchain.blockscout.com/address/0x6197151d178f35b9e5538a09df245ec7cc816692) (can only anchor a day that has already ended)
- `TrnchTiaAnchor`, `TrnchHeatAnchor`, `TrnchExclusionRegistry`: no funds, no payable function, no upgrade.

Security model, trust assumptions and reviews of `TrnchLsp`, and the HEY Research Lab security review of the three deployed contracts: [SECURITY.md](SECURITY.md).

Report a vulnerability: see [trnch.fun/security](https://trnch.fun/security).

## Links

- Site: https://trnch.fun
- Track record: https://trnch.fun/tia
- Docs: https://docs.trnch.fun
- MCP server: https://trnch.fun/api/mcp
- Agents: https://trnch.fun/agents

## License

MIT
