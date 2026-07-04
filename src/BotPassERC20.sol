// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

// v2.1: migrado a SafeERC20 de OpenZeppelin. Antes usábamos una IERC20 propia
// con `bool ok = token.transferFrom(...)`, que revienta con USDT real (su
// transfer/transferFrom no devuelve bool). SafeERC20.safeTransferFrom maneja
// tanto los tokens que devuelven bool como los que no devuelven nada.
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @title BotPass v2 — Suscripción on-chain cobrando en un token ERC20 (ej. USDT)
/// @notice Igual que v1, pero el cliente paga en un stablecoin en vez de ETH.
///         Flujo del cliente: 1) approve(botpass, price) en el token,
///         2) subscribe() acá. Pagar de nuevo extiende el vencimiento.
contract BotPassERC20 {
    using SafeERC20 for IERC20;

    // ---- Estado ----

    address public owner;   // quién administra y cobra (vos)
    IERC20  public token;   // el token aceptado (ej. el contrato de USDT)
    uint256 public price;   // precio por período, en unidades del token
                            // (OJO: USDT usa 6 decimales → 10 USDT = 10_000000)
    uint256 public period;  // duración del período, en segundos

    mapping(address => uint256) public expiresAt;

    // ---- Eventos ----

    event Subscribed(address indexed user, uint256 newExpiry, uint256 paid);
    event Withdrawn(address indexed to, uint256 amount);
    event PriceChanged(uint256 oldPrice, uint256 newPrice);

    // ---- Constructor ----

    /// @param _token dirección del contrato del token ERC20 a aceptar
    constructor(address _token, uint256 _price, uint256 _period) {
        owner = msg.sender;
        token = IERC20(_token);   // "envolvemos" la dirección con la interfaz
        price = _price;
        period = _period;
    }

    // ---- Modifier ----

    modifier onlyOwner() {
        require(msg.sender == owner, "BotPass: solo el owner");
        _;
    }

    // ---- Funciones que cambian estado ----

    /// @notice El cliente se suscribe/renueva. NO es `payable`: no se manda ETH,
    ///         el pago es en tokens y se cobra con transferFrom.
    /// @dev REQUISITO: el cliente tuvo que llamar antes a
    ///      token.approve(address(este_contrato), price). Sin ese permiso,
    ///      safeTransferFrom revierte.
    function subscribe() external {
        // Tiramos del pago: mueve `price` tokens del cliente a este contrato.
        // safeTransferFrom revierte si falla, sin importar si el token devuelve
        // bool (USDC), no devuelve nada (USDT real) o devuelve false.
        token.safeTransferFrom(msg.sender, address(this), price);

        // Misma lógica de extensión que v1: si sigue vigente, apila; si no,
        // arranca desde ahora.
        uint256 base = expiresAt[msg.sender] > block.timestamp
            ? expiresAt[msg.sender]
            : block.timestamp;

        expiresAt[msg.sender] = base + period;

        emit Subscribed(msg.sender, expiresAt[msg.sender], price);
    }

    /// @notice El owner retira todos los tokens acumulados.
    function withdraw() external onlyOwner {
        uint256 amount = token.balanceOf(address(this));
        token.safeTransfer(owner, amount);
        emit Withdrawn(owner, amount);
    }

    /// @notice El owner cambia el precio (en unidades del token).
    function setPrice(uint256 _newPrice) external onlyOwner {
        emit PriceChanged(price, _newPrice);
        price = _newPrice;
    }

    // ---- Lecturas (gratis, `view`) ----

    function isActive(address user) external view returns (bool) {
        return expiresAt[user] >= block.timestamp;
    }

    function timeLeft(address user) external view returns (uint256) {
        if (expiresAt[user] <= block.timestamp) return 0;
        return expiresAt[user] - block.timestamp;
    }
}

