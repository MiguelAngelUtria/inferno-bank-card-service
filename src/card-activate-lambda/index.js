const ActivateCard = require("./application/usecases/activateCard");
const DynamoDBCardRepository = require("./infrastructure/adapters/dynamoDBCardRepository");
const SQSMessageBroker = require("./infrastructure/adapters/sqsMessageBroker");

exports.handler = async (event) => {
  try {
    const { userId, email } = JSON.parse(event.body);
    if (!userId || !email) return { statusCode: 400, body: JSON.stringify({ message: "'userId' y 'email' son requeridos" }) };

    const cardRepository = new DynamoDBCardRepository();
    const messageBroker = new SQSMessageBroker();
    const activateCardUseCase = new ActivateCard(cardRepository, messageBroker);
    const result = await activateCardUseCase.execute({ userId, userEmail: email });

    return { statusCode: 200, body: JSON.stringify({ message: "Tarjeta activada exitosamente", ...result }) };
  } catch (error) {
    return { statusCode: 400, body: JSON.stringify({ message: error.message }) };
  }
};