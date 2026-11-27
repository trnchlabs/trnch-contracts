// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";

/**
 * TrnchTiaAnchor - l'ancrage public du track record TIA (/tia).
 *
 * Chaque jour UTC fige par le backend a une empreinte SHA-256, deja publique sur /tia. Ce contrat
 * n'enregistre que la paire (jour, empreinte), une seule fois par jour : n'importe qui peut verifier
 * que le track record publie n'a pas ete reecrit apres coup.
 *
 * Rien d'autre n'est publie : ni decision, ni categorie, ni seuil, ni liste de jetons, ni methode.
 * Aucun fonds (aucune fonction payable, pas de receive / fallback), aucune mise a jour du code.
 *
 * - `day` : le jour UTC au format AAAAMMJJ (20261028 = 28 octobre 2026), date reelle du calendrier, et deja
 *   terminee a l'heure du bloc : une cle de publieur volee ne peut pas reserver un jour a venir (audit du 20/11) ;
 * - `root` : l'empreinte SHA-256 du jour (32 octets), jamais nulle ;
 * - `publisher` : la seule adresse qui ancre (cle chaude du backend) ; l'owner (Safe) la remplace ;
 * - owner en deux temps (`Ownable2Step`), renonciation interdite (sans owner, plus de rotation possible).
 */
contract TrnchTiaAnchor is Ownable2Step {
    /// La seule adresse autorisee a ancrer.
    address public publisher;

    mapping(uint32 day => bytes32 root) private _roots;

    event Anchored(uint32 indexed day, bytes32 root);
    event PublisherUpdated(address indexed previousPublisher, address indexed newPublisher);

    error NotPublisher();
    error ZeroAddress();
    error InvalidDay(uint32 day);
    error DayNotOver(uint32 day);
    error ZeroRoot();
    error AlreadyAnchored(uint32 day);
    error RenounceDisabled();

    constructor(address initialOwner, address initialPublisher) Ownable(initialOwner) {
        if (initialPublisher == address(0)) revert ZeroAddress();
        publisher = initialPublisher;
        emit PublisherUpdated(address(0), initialPublisher);
    }

    /// Ancre l'empreinte d'un jour. Une seule fois par jour : une reecriture est refusee.
    function anchor(uint32 day, bytes32 root) external {
        if (msg.sender != publisher) revert NotPublisher();
        if (!_validDay(day)) revert InvalidDay(day);
        if (_daysFromCivil(day / 10_000, (day / 100) % 100, day % 100) >= block.timestamp / 1 days) revert DayNotOver(day);
        if (root == bytes32(0)) revert ZeroRoot();
        if (_roots[day] != bytes32(0)) revert AlreadyAnchored(day);
        _roots[day] = root;
        emit Anchored(day, root);
    }

    /// L'empreinte ancree d'un jour, ou zero s'il ne l'est pas.
    function rootOf(uint32 day) external view returns (bytes32) {
        return _roots[day];
    }

    /// Remplace le publieur (cle perdue ou exposee). L'ancien ne peut plus rien ancrer.
    function setPublisher(address newPublisher) external onlyOwner {
        if (newPublisher == address(0)) revert ZeroAddress();
        emit PublisherUpdated(publisher, newPublisher);
        publisher = newPublisher;
    }

    function renounceOwnership() public pure override {
        revert RenounceDisabled();
    }

    /// AAAAMMJJ, annee 2000-2999, une date qui existe (mois de 28 a 31 jours, annees bissextiles).
    function _validDay(uint32 day) internal pure returns (bool) {
        uint32 y = day / 10_000;
        uint32 m = (day / 100) % 100;
        uint32 d = day % 100;
        if (y < 2000 || y > 2999 || m < 1 || m > 12 || d < 1) return false;
        uint32 last = 31;
        if (m == 2) last = (y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)) ? 29 : 28;
        else if (m == 4 || m == 6 || m == 9 || m == 11) last = 30;
        return d <= last;
    }

    /// Jours depuis le 1970-01-01 (algorithme days_from_civil de H. Hinnant ; annee >= 2000, rien de negatif).
    function _daysFromCivil(uint256 y, uint256 m, uint256 d) internal pure returns (uint256) {
        if (m <= 2) y -= 1;
        uint256 era = y / 400;
        uint256 yoe = y - era * 400;
        uint256 mp = m > 2 ? m - 3 : m + 9;
        uint256 doy = (153 * mp + 2) / 5 + d - 1;
        uint256 doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
        return era * 146_097 + doe - 719_468;
    }
}
