# trnch contracts

Smart contracts of [trnch](https://trnch.fun), the non-custodial trading terminal on Robinhood Chain: best-of-8-router quotes, a rug and honeypot check on every new token (the Heat), and Earn on Morpho.

All trading logic stays off-chain. These contracts only record public facts so that anyone can verify them.

## Contracts

| Contract | Purpose | Robinhood Chain (4663) |
|---|---|---|
| `TrnchTiaAnchor` | Anchors the daily SHA-256 root of the public TIA track record, once per UTC day, so the record cannot be rewritten afterwards. | [`0x9d354891Df149B93293262B91161a10b61c884A3`](https://robinhoodchain.blockscout.com/address/0x9d354891df149b93293262b91161a10b61c884a3) |
| `TrnchHeatAnchor` | Anchors the Merkle root of the Heat ranking every 5 minutes, so each ranking can be verified afterwards. | [`0x0F070F1beAB8fB5fC703d0Af994B1e5FECBd49A5`](https://robinhoodchain.blockscout.com/address/0x0f070f1beab8fb5fc703d0af994b1e5fecbd49a5) |
| `TrnchExclusionRegistry` | Public registry of the tokens trnch keeps out of the Heat, with their public category, queryable by any app. | [`0x4eB7399C64780c1026bBEA809FA3f59FCEc6229D`](https://robinhoodchain.blockscout.com/address/0x4eb7399c64780c1026bbea809fa3f59fcec6229d) |

The deployed source is verified on Blockscout. Files here are byte-for-byte the deployed source.

## Build and test

Requires [Foundry](https://getfoundry.sh).

```sh
forge install foundry-rs/forge-std@v1.16.2 OpenZeppelin/openzeppelin-contracts@v5.7.0 --no-git
forge test
```

## Security

- Owner: a Safe multisig, two-step ownership, renounce disabled.
- Publisher: a dedicated hot key that can only anchor a day that has already ended. The owner can rotate it.
- No funds, no payable function, no upgrade.

Report a vulnerability: see [trnch.fun/security](https://trnch.fun/security).

## Links

- Site: https://trnch.fun
- Track record: https://trnch.fun/tia
- Docs: https://docs.trnch.fun
- MCP server: https://trnch.fun/api/mcp
- Agents: https://trnch.fun/agents

## License

MIT
