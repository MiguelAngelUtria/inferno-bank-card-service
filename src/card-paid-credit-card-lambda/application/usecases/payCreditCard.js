class PayCreditCard {
  constructor(cardRepository, transactionRepository, messageBroker) {
    this.cardRepository = cardRepository;
    this.transactionRepository = transactionRepository;
    this.messageBroker = messageBroker;
  }
  async execute({ cardId, amount, userEmail }) {
    const card = await this.cardRepository.findById(cardId);
    if (!card) throw new Error("Tarjeta no encontrada");
    if (card.type !== 'CREDIT') throw new Error("Solo se puede pagar el saldo de tarjetas de crédito");
    const newBalance = card.balance + amount;
    await this.cardRepository.updateBalance(cardId, newBalance);
    await this.transactionRepository.save({ cardId, amount, merchant: "PSE", type: "PAYMENT_BALANCE" });
    const notificationMessage = {
      type: "TRANSACTION_PAID",
      data: { email: userEmail, amount, date: new Date().toISOString() }
    };
    await this.messageBroker.sendMessage(notificationMessage);
    return { cardId, newBalance };
  }
}
module.exports = PayCreditCard;