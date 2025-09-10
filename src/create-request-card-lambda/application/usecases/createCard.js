const { v4: uuidv4 } = require("uuid");
const Card = require("../../domain/card");

class CreateCard {
  constructor(cardRepository, userRepository, messageBroker) {
    this.cardRepository = cardRepository;
    this.userRepository = userRepository;
    this.messageBroker = messageBroker;
  }

  async execute(requestData) {
    const { userId, request } = requestData;
    const user = await this.userRepository.findById(userId);

    if (!user) throw new Error(`Usuario con ID ${userId} no encontrado.`);

    let card;
    if (request === "DEBIT") {
      card = new Card({ uuid: uuidv4(), user_id: userId, type: "DEBIT", status: "ACTIVATED", balance: 0, createdAt: new Date().toISOString() });
    } else if (request === "CREDIT") {
      const score = Math.floor(Math.random() * 101);
      const amount = 100 + (score / 100) * (10000000 - 100);
      card = new Card({ uuid: uuidv4(), user_id: userId, type: "CREDIT", status: "PENDING", balance: Math.round(amount), createdAt: new Date().toISOString() });
    } else {
      throw new Error("Tipo de solicitud de tarjeta no válido");
    }

    await this.cardRepository.save(card);

    const notificationMessage = {
      type: "CARD.CREATE",
      data: { email: user.email, type: card.type, amount: card.balance, date: card.createdAt }
    };
    await this.messageBroker.sendMessage(notificationMessage);

    return card;
  }
}
module.exports = CreateCard;