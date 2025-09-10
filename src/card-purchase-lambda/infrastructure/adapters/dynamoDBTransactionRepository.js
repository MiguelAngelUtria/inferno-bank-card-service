const { DynamoDBClient } = require("@aws-sdk/client-dynamodb");
const { DynamoDBDocumentClient, PutCommand } = require("@aws-sdk/lib-dynamodb");
const TransactionRepository = require("../../application/ports/transactionRepository");

const client = new DynamoDBClient({});
const docClient = DynamoDBDocumentClient.from(client);
const TABLE_NAME = process.env.TRANSACTION_TABLE_NAME;

class DynamoDBTransactionRepository extends TransactionRepository {
  async save(transaction) {
    const command = new PutCommand({
      TableName: TABLE_NAME,
      Item: { ...transaction },
    });
    return docClient.send(command);
  }
}

module.exports = DynamoDBTransactionRepository;