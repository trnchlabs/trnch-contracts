// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script, console} from "forge-std/Script.sol";
import {TrnchExclusionRegistry} from "../src/TrnchExclusionRegistry.sol";

/**
 * Calldata de deploiement de TrnchExclusionRegistry, SANS diffusion : rien n'est signe ni envoye. Vincent deploie depuis le Safe
 * (transaction vers le contrat CreateCall de Safe, `performCreate(0, initcode)`), puis pose l'adresse.
 *
 * Variables d'environnement :
 * - EXCLUSION_REGISTRY_OWNER       le Safe de TRNCH (owner : seul a pouvoir remplacer le publieur)
 * - EXCLUSION_REGISTRY_PUBLISHER   adresse publique de la cle chaude dediee (EXCLUSION_REGISTRY_PUBLISHER_KEY cote serveur)
 * - EXCLUSION_REGISTRY_ADDRESS     (facultatif) le contrat deja deploye : imprime aussi la calldata de `setPublisher` (rotation)
 *
 * L'adresse deployee vit ensuite dans EXCLUSION_REGISTRY_ADDRESS (Vercel), lue par src/lib/chains/. Usage :
 *   forge script script/DeployTrnchExclusionRegistry.s.sol
 */
contract DeployTrnchExclusionRegistry is Script {
    function run() external view {
        address owner = vm.envAddress("EXCLUSION_REGISTRY_OWNER");
        address publisher = vm.envAddress("EXCLUSION_REGISTRY_PUBLISHER");
        require(owner != address(0) && publisher != address(0), "owner and publisher required");
        require(owner != publisher, "owner and publisher must differ");

        bytes memory initcode = abi.encodePacked(type(TrnchExclusionRegistry).creationCode, abi.encode(owner, publisher));
        console.log("contract: TrnchExclusionRegistry");
        console.log("owner (Safe):", owner);
        console.log("publisher:", publisher);
        console.log("initcode bytes:", initcode.length);
        console.log("initcode keccak256:");
        console.logBytes32(keccak256(initcode));
        console.log("initcode (deploy data):");
        console.logBytes(initcode);
        console.log("Safe CreateCall calldata, performCreate(uint256 value, bytes deploymentData):");
        console.logBytes(abi.encodeWithSignature("performCreate(uint256,bytes)", uint256(0), initcode));

        address deployed = vm.envOr("EXCLUSION_REGISTRY_ADDRESS", address(0));
        if (deployed != address(0)) {
            console.log("setPublisher calldata, to:", deployed);
            console.logBytes(abi.encodeWithSignature("setPublisher(address)", publisher));
        }
    }
}
