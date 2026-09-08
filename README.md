ansible-galaxy role init video_stream

ansible-galaxy role init nginx

ansible-playbook -i hosts certs.yml

ansible-playbook -i hosts videoconference.yml

ansible-playbook -i hosts videoconference_frontend.yml


ansible-playbook -i hosts stream_server.yml



ansible all -m debug -a 