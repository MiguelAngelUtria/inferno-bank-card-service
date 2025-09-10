const GenerateReport = require("./application/usecases/generateReport");
const DynamoDBTransactionRepository = require("./infrastructure/adapters/dynamoDBTransactionRepository");
const S3Repository = require("./infrastructure/adapters/s3Repository");
const SQSMessageBroker = require("./infrastructure/adapters/sqsMessageBroker"); // <-- 1. Importa el broker

exports.handler = async (event) => {
  try {
    const { card_id } = event.pathParameters;
    const { start, end, email } = event.queryStringParameters;
    if (!start || !end || !email) {
      return { 
        statusCode: 400, 
        body: JSON.stringify({ message: "Los parámetros 'start', 'end' y 'email' son requeridos" }) 
      };
    }

    const transactionRepository = new DynamoDBTransactionRepository();
    const storageRepository = new S3Repository();
    const messageBroker = new SQSMessageBroker(); // <-- 2. Crea una instancia del broker
    
    // 3. Pasa el messageBroker al constructor del caso de uso
    const generateReportUseCase = new GenerateReport(transactionRepository, storageRepository, messageBroker);

    const result = await generateReportUseCase.execute({ 
      cardId: card_id, 
      startDate: start, 
      endDate: end,
      email: email 
    });
    
    return {
      statusCode: 200,
      body: JSON.stringify({ message: "Reporte generado exitosamente. Se enviará por correo.", ...result }),
    };
  } catch (error) {
    return {
      statusCode: 400,
      body: JSON.stringify({ message: error.message }),
    };
  }
};