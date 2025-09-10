const ProcessPurchase = require("./application/usecases/processPurchase");
const DynamoDBCardRepository = require("./infrastructure/adapters/dynamoDBCardRepository");
const DynamoDBTransactionRepository = require("./infrastructure/adapters/dynamoDBTransactionRepository");
const SQSMessageBroker = require("./infrastructure/adapters/sqsMessageBroker"); // <-- 1. Importamos el broker

exports.handler = async (event) => {
  try {
    // 2. Leemos también el 'email' del body de la solicitud
    const { cardId, amount, merchant, email } = JSON.parse(event.body);

    if (!cardId || !amount || !merchant || !email) { // Añadimos la validación para email
      return {
        statusCode: 400,
        body: JSON.stringify({ message: "Faltan parámetros: cardId, amount, merchant y email son requeridos" }),
      };
    }

    const cardRepository = new DynamoDBCardRepository();
    const transactionRepository = new DynamoDBTransactionRepository();
    const messageBroker = new SQSMessageBroker(); // <-- 3. Creamos una instancia del broker

    // 4. Pasamos el messageBroker al constructor del caso de uso
    const processPurchaseUseCase = new ProcessPurchase(cardRepository, transactionRepository, messageBroker);

    // Y también pasamos el email al método execute
    const result = await processPurchaseUseCase.execute({ cardId, amount, merchant, userEmail: email });

    return {
      statusCode: 200,
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        message: "Compra exitosa",
        ...result,
      }),
    };
  } catch (error) {
    console.error(error);
    const statusCode = error.message.includes("Fondos insuficientes") || 
                       error.message.includes("Límite de crédito excedido") ||
                       error.message.includes("Tarjeta no activa") ||
                       error.message.includes("Tarjeta no encontrada") 
                       ? 400 : 500;
                       
    return {
      statusCode: statusCode,
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ message: error.message }),
    };
  }
};