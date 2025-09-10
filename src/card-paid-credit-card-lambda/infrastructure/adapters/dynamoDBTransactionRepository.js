const { DynamoDBClient } = require("@aws-sdk/client-dynamodb");
const { DynamoDBDocumentClient, PutCommand } = require("@aws-sdk/lib-dynamodb");
const { v4: uuidv4 } = require("uuid");

const client = new DynamoDBClient({});
const docClient = DynamoDBDocumentClient.from(client);
const TABLE_NAME = process.env.TRANSACTION_TABLE_NAME;

class DynamoDBTransactionRepository {
  async save(transactionData) {
    const transaction = {
        uuid: uuidv4(),
        ...transactionData,
        createdAt: new Date().toISOString()
    }
    const command = new PutCommand({ TableName: TABLE_NAME, Item: transaction });
    return docClient.send(command);
  }
}
module.exports = DynamoDBTransactionRepository;