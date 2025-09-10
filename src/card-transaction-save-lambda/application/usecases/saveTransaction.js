class SaveTransaction {
  constructor(cardRepository, transactionRepository, messageBroker) {
    this.cardRepository = cardRepository;
    this.transactionRepository = transactionRepository;
    this.messageBroker = messageBroker;
  }
  async execute({ cardId, amount, userEmail }) {
    const card = await this.cardRepository.findById(cardId);
    if (!card) throw new Error("Tarjeta no encontrada");
    if (card.type !== 'DEBIT') throw new Error("Solo se puede añadir saldo a tarjetas de débito");
    const newBalance = card.balance + amount;
    await this.cardRepository.updateBalance(cardId, newBalance);
    const transaction = await this.transactionRepository.save({ cardId, amount, merchant: "SAVING", type: "SAVING" });
    const notificationMessage = {
      type: "TRANSACTION_SAVE",
      data: { email: userEmail, amount, date: new Date().toISOString() }
    };
    await this.messageBroker.sendMessage(notificationMessage);
    return { cardId, newBalance };
  }
}
module.exports = SaveTransaction;