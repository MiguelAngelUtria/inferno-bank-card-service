class Transaction {
  constructor({ uuid, cardId, amount, merchant, type, createdAt }) {
    this.uuid = uuid;
    this.cardId = cardId;
    this.amount = amount;
    this.merchant = merchant;
    this.type = type; // 'PURCHASE'
    this.createdAt = createdAt;
  }
}

module.exports = Transaction;