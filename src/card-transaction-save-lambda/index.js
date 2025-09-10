const SaveTransaction = require("./application/usecases/saveTransaction");
const DynamoDBCardRepository = require("./infrastructure/adapters/dynamoDBCardRepository");
const DynamoDBTransactionRepository = require("./infrastructure/adapters/dynamoDBTransactionRepository");
const SQSMessageBroker = require("./infrastructure/adapters/sqsMessageBroker");

exports.handler = async (event) => {
  try {
    const { card_id } = event.pathParameters;
    const { amount, email } = JSON.parse(event.body);
    if (!amount || !email) return { statusCode: 400, body: JSON.stringify({ message: "Se requieren 'amount' y 'email'" }) };

    const cardRepository = new DynamoDBCardRepository();
    const transactionRepository = new DynamoDBTransactionRepository();
    const messageBroker = new SQSMessageBroker();
    const saveTransactionUseCase = new SaveTransaction(cardRepository, transactionRepository, messageBroker);
    const result = await saveTransactionUseCase.execute({ cardId: card_id, amount, userEmail: email });

    return { statusCode: 200, body: JSON.stringify({ message: "Saldo añadido exitosamente", ...result }) };
  } catch (error) {
    return { statusCode: 400, body: JSON.stringify({ message: error.message }) };
  }
};