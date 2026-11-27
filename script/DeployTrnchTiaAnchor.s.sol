// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script, console} from "forge-std/Script.sol";
import {TrnchTiaAnchor} from "../src/TrnchTiaAnchor.sol";

/**
 * Deploiement de TrnchTiaAnchor (ancrage du track record TIA). Rien de specifique a une chaine ici : la
 * chaine vient de --rpc-url, les adresses de l'environnement. Le script refuse une autre chaine que
 * Robinhood Chain (4663) : le track record TIA n'existe que la.
 *
 * Variables d'environnement attendues :
 * - DEPLOYER_PRIVATE_KEY   cle du compte qui deploie et paie le gaz (jamais commitee) ; n'a aucun role ensuite
 * - TIA_ANCHOR_OWNER       owner (le Safe de TRNCH) : seul a pouvoir remplacer le publieur
 * - TIA_ANCHOR_PUBLISHER   adresse publique de la cle chaude dediee du backend (TIA_ANCHOR_PUBLISHER_KEY)
 *
 * Usage :
 *   forge script script/DeployTrnchTiaAnchor.s.sol --rpc-url <RPC 4663> --broadcast
 */
contract DeployTrnchTiaAnchor is Script {
    function run() external returns (TrnchTiaAnchor anchorContract) {
        require(block.chainid == 4663, "Robinhood Chain (4663) only");
        uint256 deployerPrivateKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        address owner = vm.envAddress("TIA_ANCHOR_OWNER");
        address publisher = vm.envAddress("TIA_ANCHOR_PUBLISHER");
        require(owner != publisher, "owner and publisher must differ");
        require(owner.code.length > 0, "owner must be the Safe (a contract)");

        vm.startBroadcast(deployerPrivateKey);
        anchorContract = new TrnchTiaAnchor(owner, publisher);
        vm.stopBroadcast();

        console.log("TrnchTiaAnchor deployed at:", address(anchorContract));
        console.log("owner:", anchorContract.owner());
        console.log("publisher:", anchorContract.publisher());
    }
}
