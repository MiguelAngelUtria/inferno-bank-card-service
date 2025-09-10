const CreateCard = require("./application/usecases/createCard");
const DynamoDBCardRepository = require("./infrastructure/adapters/dynamoDBCardRepository");
const UserRepository = require("./infrastructure/adapters/userRepository");
const SQSMessageBroker = require("./infrastructure/adapters/sqsMessageBroker");

exports.handler = async (event) => {
  for (const record of event.Records) {
    try {
      const requestData = JSON.parse(record.body);
      console.log("Procesando solicitud de tarjeta:", requestData);

      const cardRepository = new DynamoDBCardRepository();
      const userRepository = new UserRepository();
      const messageBroker = new SQSMessageBroker();

      const createCardUseCase = new CreateCard(cardRepository, userRepository, messageBroker);

      await createCardUseCase.execute(requestData);

      console.log(`Tarjeta ${requestData.request} creada y notificada para el usuario ${requestData.userId}`);
    } catch (error) {
      console.error("Error procesando mensaje de creación de tarjeta:", error);
      throw error;
    }
  }
};