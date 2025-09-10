// domain/card.js
class Card {
  constructor({ uuid, user_id, type, status, balance, createdAt }) {
    this.uuid = uuid;
    this.user_id = user_id;
    this.type = type; // 'DEBIT' or 'CREDIT'
    this.status = status; // 'ACTIVATED' or 'PENDING'
    this.balance = balance;
    this.createdAt = createdAt;
  }
}

module.exports = Card;