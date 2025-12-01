from fastapi import FastAPI
from pydantic import BaseModel
import os
import socket
import time


class HealthResponse(BaseModel):
    status: str
    version: str
    hostname: str
    timestamp: float


class GreetingResponse(BaseModel):
    message: str
    version: str
    hostname: str


app = FastAPI(title="Canary Demo API")


def get_version() -> str:
    return os.getenv("APP_VERSION", "v1")


@app.get("/healthz", response_model=HealthResponse)
def health() -> HealthResponse:
    return HealthResponse(
        status="ok",
        version=get_version(),
        hostname=socket.gethostname(),
        timestamp=time.time(),
    )


@app.get("/greet", response_model=GreetingResponse)
def greet(name: str = "friend") -> GreetingResponse:
    version = get_version()
    return GreetingResponse(
        message=f"Hello {name}, you are served by {version}",
        version=version,
        hostname=socket.gethostname(),
    )

