const { S3Client, PutObjectCommand } = require("@aws-sdk/client-s3");
const { v4: uuidv4 } = require("uuid");

const s3Client = new S3Client({});
const BUCKET_NAME = process.env.REPORTS_BUCKET_NAME;

class S3Repository {
  async save(fileContent) {
    const fileName = `report-${uuidv4()}.csv`;
    const command = new PutObjectCommand({
      Bucket: BUCKET_NAME,
      Key: fileName,
      Body: fileContent,
      ContentType: "text/csv",
    });
    await s3Client.send(command);
    
    // Devolvemos la URL del objeto. Reemplaza 'us-east-1' si usas otra región.
    return `https://${BUCKET_NAME}.s3.us-east-1.amazonaws.com/${fileName}`;
  }
}
module.exports = S3Repository;