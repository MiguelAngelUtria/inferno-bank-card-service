class CardRepository {
  async findById(cardId) {
    throw new Error("Método 'findById' no implementado");
  }

  async updateBalance(cardId, newBalance) {
    throw new Error("Método 'updateBalance' no implementado");
  }
}

module.exports = CardRepository;