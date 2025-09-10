class ActivateCard {
  constructor(cardRepository, messageBroker) {
    this.cardRepository = cardRepository;
    this.messageBroker = messageBroker;
  }
  async execute({ userId, userEmail }) {
    const creditCard = await this.cardRepository.findCreditCardByUserId(userId);
    if (!creditCard) throw new Error("Tarjeta de crédito no encontrada.");
    if (creditCard.status === "ACTIVATED") throw new Error("La tarjeta ya se encuentra activa.");
    await this.cardRepository.updateStatus(creditCard.uuid, "ACTIVATED");
    const notificationMessage = {
      type: "CARD_ACTIVATE",
      data: { email: userEmail, type: "CREDIT", amount: creditCard.balance, date: new Date().toISOString() }
    };
    await this.messageBroker.sendMessage(notificationMessage);
    return { cardId: creditCard.uuid, newStatus: "ACTIVATED" };
  }
}
module.exports = ActivateCard;