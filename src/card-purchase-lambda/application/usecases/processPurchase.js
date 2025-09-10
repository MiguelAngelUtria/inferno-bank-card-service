const { v4: uuidv4 } = require("uuid");
const Transaction = require("../../domain/transaction");

class ProcessPurchase {
  // 1. Constructor modificado
  constructor(cardRepository, transactionRepository, messageBroker) {
    this.cardRepository = cardRepository;
    this.transactionRepository = transactionRepository;
    this.messageBroker = messageBroker;
  }

  // 2. Función execute modificada
  async execute({ cardId, amount, merchant, userEmail }) {
    // 1. Obtener el estado actual de la tarjeta
    const card = await this.cardRepository.findById(cardId);
    if (!card) {
      throw new Error("Tarjeta no encontrada");
    }

    // 2. Validar si la tarjeta está activa
    if (card.status !== "ACTIVATED") {
      throw new Error("La tarjeta no está activa");
    }

    // 3. Lógica de Débito vs. Crédito
    let newBalance;
    if (card.type === "DEBIT") {
      if (card.balance < amount) {
        throw new Error("Fondos insuficientes");
      }
      newBalance = card.balance - amount;
    } else if (card.type === "CREDIT") {
      if (card.balance < amount) {
        throw new Error("Límite de crédito excedido");
      }
      newBalance = card.balance - amount;
    } else {
      throw new Error("Tipo de tarjeta no soportado");
    }

    // 4. Actualizar el saldo de la tarjeta
    await this.cardRepository.updateBalance(cardId, newBalance);

    // 5. Crear y guardar el registro de la transacción
    const transaction = new Transaction({
      uuid: uuidv4(),
      cardId: cardId,
      amount: amount,
      merchant: merchant,
      type: "PURCHASE",
      createdAt: new Date().toISOString(),
    });

    await this.transactionRepository.save(transaction);

    // 3. Bloque de notificación añadido
    const notificationMessage = {
      type: "TRANSACTION_PURCHASE",
      data: {
        email: userEmail,
        merchant: merchant,
        amount: amount,
        cardId: cardId,
        date: transaction.createdAt
      }
    };
    await this.messageBroker.sendMessage(notificationMessage);

    // 6. Devolver un resultado exitoso
    return {
      transactionId: transaction.uuid,
      cardId: card.uuid,
      newBalance: newBalance,
    };
  }
}

module.exports = ProcessPurchase;