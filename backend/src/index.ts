import dotenv from 'dotenv';
import path from 'node:path';

dotenv.config();

async function fetchToken() {
    console.log("Hello world");
    const test = process.env.UID
    console.log(test);
}

fetchToken()